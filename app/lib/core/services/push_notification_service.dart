import 'dart:async';
import 'dart:io' show Platform;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../network/api_client.dart';
import '../network/api_config.dart';

/// Mendaftarkan token FCM perangkat ke backend agar gempa besar bisa dipush.
///
/// Seluruh kegagalan (Firebase belum dikonfigurasi, izin ditolak, jaringan mati)
/// ditelan dengan `debugPrint`: push adalah fitur tambahan, bukan syarat aplikasi
/// dapat dipakai. Tanpa `google-services.json` di `android/app/`, [init] kembali
/// tanpa error sehingga build tanpa Firebase tetap berjalan.
class PushNotificationService {
  PushNotificationService({ApiClient? client}) : _client = client ?? ApiClient();

  final ApiClient _client;

  /// Sudah pernah menginisialisasi Firebase di proses ini.
  ///
  /// Statis karena setiap pemanggil membuat instance baru; bila instance,
  /// `onRegistered`/`onMessageOpenedApp` terpasang berkali-kali sehingga token
  /// terkirim dobel dan navigasi dari notifikasi terjadi dua kali.
  static bool _initialized = false;

  /// Token FCM terakhir yang berhasil diterima perangkat.
  ///
  /// Disimpan statis karena `unregisterCurrentToken` dipanggil saat keluar;
  /// membaca ulang dari stream berisiko menunggu token yang tidak diputar ulang.
  static String? _lastToken;

  /// Dipanggil saat pengguna menekan notifikasi. Null bila belum dipasang.
  static void Function(RemoteMessage message)? onNotificationTap;

  /// Dipanggil saat pesan FCM masuk ketika aplikasi sedang terbuka di layar.
  static void Function(RemoteMessage message)? onForegroundMessage;

  static const MethodChannel _nativeAlertsChannel =
      MethodChannel('id.sigap/alerts');

  /// Memunculkan notifikasi sistem Android heads-up ketika pesan tiba saat app aktif.
  static Future<void> showLocalAlertNotification({
    required String title,
    required String body,
  }) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _nativeAlertsChannel.invokeMethod<void>(
        'showAlertNotification',
        {'title': title, 'body': body},
      );
    } catch (e) {
      debugPrint('Gagal menampilkan notifikasi lokal Android: $e');
    }
  }

  /// Inisialisasi Firebase, meminta izin notifikasi, lalu mendaftarkan token.
  ///
  /// Aman dipanggil berkali-kali dan di semua platform; hanya Android yang
  /// didukung untuk push pada milestone pameran. Panggilan ulang setelah logout
  /// akan mendaftarkan token lagi tanpa memasang listener ganda.
  Future<void> init() async {
    if (kIsWeb || !Platform.isAndroid) return;

    if (_initialized) {
      // Proses sudah siap; hanya perlu mendaftarkan token untuk sesi saat ini.
      await registerCurrentToken();
      return;
    }
    _initialized = true;

    try {
      await Firebase.initializeApp();
      final messaging = FirebaseMessaging.instance;

      final settings = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      if (settings.authorizationStatus == AuthorizationStatus.denied) {
        debugPrint('Izin notifikasi ditolak; push gempa tidak akan tampil.');
        return;
      }

      FirebaseMessaging.onMessageOpenedApp.listen(
        (message) => onNotificationTap?.call(message),
      );
      FirebaseMessaging.onMessage.listen(
        (message) => onForegroundMessage?.call(message),
      );

      // Backend firebase-admin v6 mengirim lewat token FCM klasik, bukan FID.
      // Pasang listener sebelum getToken() agar rotasi token ikut tersinkron.
      // ignore: deprecated_member_use
      messaging.onTokenRefresh.listen((token) async {
        await _sendToken(token);
      });

      await registerCurrentToken();
    } catch (e) {
      // Firebase tidak siap (mis. tanpa `google-services.json`); izinkan
      // percobaan ulang pada pemanggilan berikutnya.
      _initialized = false;
      debugPrint('Firebase/FCM tidak aktif: $e');
    }
  }

  /// Pesan notifikasi yang membuka aplikasi dari kondisi mati (cold start).
  ///
  /// Dipanggil layar Splash setelah navigator siap: bila diambil lebih awal,
  /// rute tujuan ditimpa oleh navigasi Splash. Selalu null bila Firebase mati.
  static Future<RemoteMessage?> takeInitialMessage() async {
    if (kIsWeb || !Platform.isAndroid) return null;
    if (Firebase.apps.isEmpty) return null;
    try {
      return await FirebaseMessaging.instance.getInitialMessage();
    } catch (e) {
      debugPrint('Gagal membaca notifikasi pembuka: $e');
      return null;
    }
  }

  /// Mengambil token FCM perangkat lalu mengirimnya ke `POST /api/me/device-token/`.
  ///
  /// Pengguna harus sudah masuk karena endpoint mensyaratkan JWT.
  Future<void> registerCurrentToken() async {
    if (kIsWeb || !Platform.isAndroid) return;
    if (Firebase.apps.isEmpty) return;
    try {
      // Memakai getToken() karena firebase-admin v6 di backend mengirim ke
      // registration token FCM klasik (bukan Firebase Installation ID).
      // ignore: deprecated_member_use
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null && token.isNotEmpty) {
        await _sendToken(token);
      }
    } catch (e) {
      debugPrint('Gagal mendaftarkan token FCM: $e');
    }
  }

  /// Membuang token perangkat ini dari backend, mis. saat pengguna keluar,
  /// agar perangkat bekas tidak lagi menerima notifikasi gempa milik akun lama.
  Future<void> unregisterCurrentToken() async {
    if (kIsWeb || !Platform.isAndroid) return;
    if (Firebase.apps.isEmpty) return;
    final token = await _currentToken();
    if (token != null && token.isNotEmpty) {
      try {
        await _client.delete(
          ApiConfig.deviceToken,
          body: {'fcm_token': token},
          requiresAuth: true,
        );
      } catch (e) {
        debugPrint('Gagal menghapus token FCM dari backend: $e');
      }
    }
    _lastToken = null;
    try {
      // ignore: deprecated_member_use
      await FirebaseMessaging.instance.deleteToken();
    } catch (e) {
      debugPrint('Gagal membatalkan registrasi FCM: $e');
    }
  }

  /// Token FCM perangkat ini; null bila belum tersedia atau Firebase mati.
  Future<String?> _currentToken() async {
    final cached = _lastToken;
    if (cached != null && cached.isNotEmpty) return cached;
    try {
      final Future<String?> tokenFuture =
          // ignore: deprecated_member_use
          FirebaseMessaging.instance.getToken();
      return await tokenFuture.timeout(const Duration(seconds: 5));
    } catch (_) {
      return null;
    }
  }

  /// Mengirim satu token ke backend; gagal jaringan diabaikan dengan log.
  Future<void> _sendToken(String token) async {
    _lastToken = token;
    try {
      await _client.post(
        ApiConfig.deviceToken,
        body: {'fcm_token': token, 'platform': 'android'},
        requiresAuth: true,
      );
    } catch (e) {
      debugPrint('Gagal mendaftarkan token FCM: $e');
    }
  }
}
