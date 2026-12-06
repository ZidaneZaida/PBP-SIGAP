import 'dart:async';
import 'package:flutter/foundation.dart';

/// Kanal event global untuk memberi tahu aplikasi saat sesi JWT tidak dapat diperpanjang.
///
/// Memakai debounce singkat agar beberapa permintaan paralel yang gagal 401
/// bersamaan hanya memicu satu kali navigasi ke layar Login.
class SessionEvents {
  SessionEvents._();

  /// Instance tunggal [SessionEvents].
  static final SessionEvents instance = SessionEvents._();

  final StreamController<void> _controller = StreamController<void>.broadcast();
  DateTime? _lastEmittedAt;
  static const Duration _debounceWindow = Duration(seconds: 2);

  /// Stream yang memancarkan event saat sesi pengguna berakhir permanen.
  Stream<void> get onExpired => _controller.stream;

  /// Memancarkan event sesi berakhir bila berada di luar jendela debounce.
  void emitExpired() {
    final now = DateTime.now();
    if (_lastEmittedAt != null &&
        now.difference(_lastEmittedAt!) < _debounceWindow) {
      return;
    }
    _lastEmittedAt = now;
    _controller.add(null);
  }

  /// Mereset jendela debounce untuk keperluan pengujian unit.
  @visibleForTesting
  void resetDebounce() {
    _lastEmittedAt = null;
  }
}

