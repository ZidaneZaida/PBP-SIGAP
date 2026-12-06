import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../storage/secure_kv_store.dart';

/// Pengelola penyimpanan token JWT dan data user lokal di penyimpanan terenkripsi.
///
/// Menyediakan migrasi otomatis satu kali dari [SharedPreferences] lama agar
/// pengguna yang memperbarui aplikasi tidak langsung ter-logout.
class TokenManager {
  static const String _keyAccess = 'sigap_access_token';
  static const String _keyRefresh = 'sigap_refresh_token';
  static const String _keyUser = 'sigap_user_data';

  static SecureKeyValueStore _store = FlutterSecureKeyValueStore();

  /// Mengganti backend penyimpanan dengan implementasi tiruan saat pengujian.
  @visibleForTesting
  static void overrideStoreForTesting(SecureKeyValueStore? customStore) {
    _store = customStore ?? FlutterSecureKeyValueStore();
  }

  /// Membaca [key] dari secure storage, atau memigrasikannya bila masih ada
  /// salinan lama di [SharedPreferences].
  static Future<String?> _readWithMigration(String key) async {
    final secureVal = await _store.read(key);
    if (secureVal != null) {
      return secureVal;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final legacyVal = prefs.getString(key);
      if (legacyVal != null && legacyVal.isNotEmpty) {
        await _store.write(key, legacyVal);
        await prefs.remove(key);
        return legacyVal;
      }
    } catch (_) {
      // Abaikan kegagalan membaca SharedPreferences pada lingkungan terisolasi.
    }
    return null;
  }

  /// Menyimpan access token dan refresh token ke secure storage.
  static Future<void> saveTokens({
    required String access,
    required String refresh,
  }) async {
    await _store.write(_keyAccess, access);
    await _store.write(_keyRefresh, refresh);
  }

  /// Mengambil access token saat ini.
  static Future<String?> getAccessToken() => _readWithMigration(_keyAccess);

  /// Mengambil refresh token saat ini.
  static Future<String?> getRefreshToken() => _readWithMigration(_keyRefresh);

  /// Menyimpan informasi profil ringkas user ke secure storage.
  static Future<void> saveUserData(Map<String, dynamic> userData) async {
    await _store.write(_keyUser, jsonEncode(userData));
  }

  /// Mengambil data user yang tersimpan.
  static Future<Map<String, dynamic>?> getUserData() async {
    final raw = await _readWithMigration(_keyUser);
    if (raw == null || raw.isEmpty) return null;
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  /// Menghapus seluruh kredensial dari secure storage maupun sisa SharedPreferences.
  static Future<void> clear() async {
    await _store.delete(_keyAccess);
    await _store.delete(_keyRefresh);
    await _store.delete(_keyUser);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_keyAccess);
      await prefs.remove(_keyRefresh);
      await prefs.remove(_keyUser);
    } catch (_) {
      // Abaikan bila SharedPreferences belum siap.
    }
  }

  /// Mengecek apakah sesi login masih tersedia (refresh token atau access token aktif).
  static Future<bool> isLoggedIn() async {
    final refresh = await getRefreshToken();
    if (refresh != null && refresh.isNotEmpty) {
      return true;
    }
    final access = await getAccessToken();
    return access != null && access.isNotEmpty;
  }
}
