import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Abstraksi penyimpanan pasangan key-value terenkripsi untuk kredensial SIGAP.
abstract class SecureKeyValueStore {
  /// Membaca nilai tersimpan untuk [key], atau `null` bila belum ada.
  Future<String?> read(String key);

  /// Menulis [value] untuk [key] ke penyimpanan aman.
  Future<void> write(String key, String value);

  /// Menghapus entri [key] dari penyimpanan aman.
  Future<void> delete(String key);
}

/// Implementasi produksi berbasis [FlutterSecureStorage].
///
/// Saat berjalan di lingkungan `flutter test` (`FLUTTER_TEST` aktif) tanpa
/// injeksi [storage] khusus, otomatis memakai penyimpanan memori agar tidak
/// memicu soket D-Bus/platform channel asli di dalam zona `FakeAsync`.
class FlutterSecureKeyValueStore implements SecureKeyValueStore {
  final FlutterSecureStorage _storage;
  final InMemoryKeyValueStore _fallback = InMemoryKeyValueStore();
  final bool _useInMemoryForFlutterTest;

  /// Membuat store terenkripsi dengan opsi Android KeyStore standar.
  FlutterSecureKeyValueStore({FlutterSecureStorage? storage})
    : _storage =
          storage ?? const FlutterSecureStorage(aOptions: AndroidOptions()),
      _useInMemoryForFlutterTest =
          storage == null &&
          !kIsWeb &&
          Platform.environment.containsKey('FLUTTER_TEST');

  @override
  Future<String?> read(String key) async {
    if (_useInMemoryForFlutterTest) {
      return _fallback.read(key);
    }
    try {
      return await _storage.read(key: key);
    } on MissingPluginException {
      return _fallback.read(key);
    }
  }

  @override
  Future<void> write(String key, String value) async {
    if (_useInMemoryForFlutterTest) {
      await _fallback.write(key, value);
      return;
    }
    try {
      await _storage.write(key: key, value: value);
    } on MissingPluginException {
      await _fallback.write(key, value);
    }
  }

  @override
  Future<void> delete(String key) async {
    if (_useInMemoryForFlutterTest) {
      await _fallback.delete(key);
      return;
    }
    try {
      await _storage.delete(key: key);
    } on MissingPluginException {
      await _fallback.delete(key);
    }
  }
}

/// Penyimpanan key-value di memori untuk pengujian unit dan widget deterministik.
class InMemoryKeyValueStore implements SecureKeyValueStore {
  final Map<String, String> _data = <String, String>{};

  @override
  Future<String?> read(String key) async => _data[key];

  @override
  Future<void> write(String key, String value) async {
    _data[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _data.remove(key);
  }
}
