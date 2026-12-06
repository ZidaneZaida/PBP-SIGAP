import 'dart:async';
import 'dart:io' show Platform;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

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

      final settings = await messaging.requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.denied) {
        debugPrint('Izin notifikasi ditolak; push gempa tidak akan tampil.');
        return;
      }

      FirebaseMessaging.onMessageOpenedApp.listen(
        (message) => onNotificationTap?.call(message),
      );

      await registerCurrentToken();

      // FCM merotasi token (reinstall, reset, pemulihan data). Tanpa ini token
      // lama tetap tersimpan di backend dan push untuk pengguna menjadi hilang.
      messaging.onRegistered.listen((token) async {
        await _sendToken(token);
      });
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

  /// Mendaftarkan perangkat ke FCM, lalu mengirim token ke
  /// `POST /api/me/device-token/`.
  ///
  /// Pengguna harus sudah masuk karena endpoint mensyaratkan JWT.
  Future<void> registerCurrentToken() async {
    if (kIsWeb || !Platform.isAndroid) return;
    if (Firebase.apps.isEmpty) return;
    try {
      final messaging = FirebaseMessaging.instance;
      // Token dikirim lewat `onRegistered`, bukan nilai balik `register()`.
      await messaging.register();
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
    if (token == null) return;
    try {
      await _client.delete(
        ApiConfig.deviceToken,
        body: {'fcm_token': token},
        requiresAuth: true,
      );
    } catch (e) {
      debugPrint('Gagal menghapus token FCM dari backend: $e');
    }
    try {
      await FirebaseMessaging.instance.unregister();
    } catch (e) {
      debugPrint('Gagal membatalkan registrasi FCM: $e');
    }
  }

  /// Token FCM perangkat ini; null bila belum tersedia atau Firebase mati.
  ///
  /// Memakai token yang sudah tersimpan agar keluar tidak menunggu stream;
  /// hanya bila belum ada, menunggu `onRegistered` paling lama 5 detik.
  Future<String?> _currentToken() async {
    final cached = _lastToken;
    if (cached != null && cached.isNotEmpty) return cached;
    try {
      return await FirebaseMessaging.instance.onRegistered
          .first
          .timeout(const Duration(seconds: 5));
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
