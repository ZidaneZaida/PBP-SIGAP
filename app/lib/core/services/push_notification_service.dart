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

  bool _initialized = false;

  /// Token FCM terakhir yang berhasil diterima perangkat.
  ///
  /// Disimpan statis karena `unregisterCurrentToken` dipanggil saat keluar;
  /// membaca ulang dari stream berisiko menunggu token yang tidak diputar ulang.
  static String? _lastToken;

  /// Token terakhir yang diketahui; null bila belum pernah diterima.
  static String? get lastKnownToken => _lastToken;

  /// Dipanggil saat pengguna menekan notifikasi. Null bila belum dipasang.
  static void Function(RemoteMessage message)? onNotificationTap;

  /// Inisialisasi Firebase, meminta izin notifikasi, lalu mendaftarkan token.
  ///
  /// Aman dipanggil berkali-kali dan di semua platform; hanya Android yang
  /// didukung untuk push pada milestone pameran.
  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    if (kIsWeb || !Platform.isAndroid) return;

    try {
      await Firebase.initializeApp();
      final messaging = FirebaseMessaging.instance;

      final settings = await messaging.requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.denied) {
        debugPrint('Izin notifikasi ditolak; push gempa tidak akan tampil.');
        return;
      }

      // Pesan yang dibuka dari latar belakang (aplikasi sebelumnya mati).
      final initial = await messaging.getInitialMessage();
      if (initial != null) onNotificationTap?.call(initial);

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
      debugPrint('Firebase/FCM tidak aktif: $e');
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
