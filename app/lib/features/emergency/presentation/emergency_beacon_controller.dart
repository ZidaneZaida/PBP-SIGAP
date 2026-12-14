/// Pengendali status suar darurat (BLE + sirene + strobo).
///
/// Dipisahkan dari widget agar seluruh logika darurat dapat diuji tanpa
/// menjalankan plugin native. Kelas ini **tidak menyentuh jaringan** dan tidak
/// menyimpan data pribadi apa pun selain koordinat terakhir di memori.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../domain/beacon_models.dart';

/// Status yang ditampilkan pada layar suar.
class BeaconScreenState {
  final bool bleActive;
  final bool sirenActive;
  final bool strobeActive;
  final MorsePattern pattern;
  final BeaconCapability bleCapability;
  final BeaconCapability torchCapability;
  final String? errorMessage;
  final bool busy;

  const BeaconScreenState({
    this.bleActive = false,
    this.sirenActive = false,
    this.strobeActive = false,
    this.pattern = MorsePattern.sos,
    this.bleCapability = BeaconCapability.inactive,
    this.torchCapability = BeaconCapability.inactive,
    this.errorMessage,
    this.busy = false,
  });

  /// `true` bila setidaknya satu saluran bantuan sedang aktif.
  bool get anyActive => bleActive || sirenActive || strobeActive;

  /// Jumlah saluran aktif, dipakai untuk ringkasan status & pengujian.
  int get activeChannelCount =>
      (bleActive ? 1 : 0) + (sirenActive ? 1 : 0) + (strobeActive ? 1 : 0);

  BeaconScreenState copyWith({
    bool? bleActive,
    bool? sirenActive,
    bool? strobeActive,
    MorsePattern? pattern,
    BeaconCapability? bleCapability,
    BeaconCapability? torchCapability,
    String? errorMessage,
    bool? busy,
    bool clearError = false,
  }) {
    return BeaconScreenState(
      bleActive: bleActive ?? this.bleActive,
      sirenActive: sirenActive ?? this.sirenActive,
      strobeActive: strobeActive ?? this.strobeActive,
      pattern: pattern ?? this.pattern,
      bleCapability: bleCapability ?? this.bleCapability,
      torchCapability: torchCapability ?? this.torchCapability,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      busy: busy ?? this.busy,
    );
  }
}

/// Pola waktu kedip Morse: `true` = lampu menyala.
///
/// Titik = 1 unit, garis = 3 unit, jeda antar simbol = 1 unit, jeda antar huruf
/// = 3 unit. Perhitungannya dipisah agar dapat diuji sebagai fungsi murni.
class MorseTimeline {
  static const Duration unit = Duration(milliseconds: 220);

  /// Mengubah kode Morse (`... --- ...`) menjadi daftar durasi nyala/mati.
  static List<({bool on, Duration duration})> build(MorsePattern pattern) {
    final timeline = <({bool on, Duration duration})>[];
    final letters = pattern.morseCode.split(' ');

    for (var l = 0; l < letters.length; l++) {
      final symbols = letters[l].split('');
      for (var s = 0; s < symbols.length; s++) {
        timeline.add((
          on: true,
          duration: symbols[s] == '-' ? unit * 3 : unit,
        ));
        final isLastSymbol = s == symbols.length - 1;
        timeline.add((
          on: false,
          duration: isLastSymbol ? unit * 3 : unit,
        ));
      }
      // Jeda antar huruf; huruf terakhir cukup 1 unit sebelum siklus berulang.
      if (l == letters.length - 1) {
        timeline[timeline.length - 1] = (
          on: false,
          duration: unit * 7,
        );
      }
    }
    return timeline;
  }
}

/// Mengatur siklus strobo Morse dengan satu timer yang selalu dibatalkan.
///
/// Siklus berhenti otomatis bila [isCancelled] mengembalikan `true`, sehingga
/// tidak ada timer yang tertinggal ketika layar ditutup.
class MorseStrobeDriver {
  final Future<void> Function(bool on) setTorch;
  final bool Function() isCancelled;

  Timer? _timer;
  List<({bool on, Duration duration})> _timeline = const [];
  int _index = 0;
  bool _torchOn = false;

  MorseStrobeDriver({required this.setTorch, required this.isCancelled});

  /// Memulai siklus kedip tanpa henti.
  void start(MorsePattern pattern) {
    stop();
    _timeline = MorseTimeline.build(pattern);
    _index = 0;
    _scheduleNext();
  }

  /// Menghentikan siklus dan memastikan lampu padam.
  void stop() {
    _timer?.cancel();
    _timer = null;
    _index = 0;
    if (_torchOn) {
      _torchOn = false;
      // Best-effort: kegagalan memadamkan lampu tidak boleh melempar.
      unawaited(setTorch(false).catchError((_) {}));
    }
  }

  void _scheduleNext() {
    if (isCancelled() || _timeline.isEmpty) {
      stop();
      return;
    }

    final step = _timeline[_index % _timeline.length];
    _index++;
    _torchOn = step.on;
    unawaited(setTorch(step.on).catchError((_) {}));
    _timer = Timer(step.duration, _scheduleNext);
  }
}

/// Kontroler status untuk layar suar darurat.
class EmergencyBeaconController extends ChangeNotifier {
  final EmergencyBeaconDevice device;

  BeaconScreenState _state = const BeaconScreenState();
  MorseStrobeDriver? _strobeDriver;
  bool _disposed = false;

  EmergencyBeaconController({required this.device});

  /// Status terkini untuk dibaca widget.
  BeaconScreenState get state => _state;

  /// Memeriksa kemampuan perangkat saat layar dibuka.
  Future<void> initialize() async {
    final ble = await device.checkBleCapability();
    final torch = await device.checkTorchCapability();
    if (_disposed) return;
    _emit(_state.copyWith(bleCapability: ble, torchCapability: torch));
  }

  /// Menyalakan/mematikan pemancar BLE.
  Future<BeaconActionResult> toggleBle() async {
    if (_state.busy) {
      return const BeaconActionResult.failure('Tunggu proses sebelumnya selesai.');
    }
    _emit(_state.copyWith(busy: true, clearError: true));

    try {
      if (_state.bleActive) {
        await device.stopBleAdvertising();
        _emit(_state.copyWith(bleActive: false, busy: false));
        return const BeaconActionResult.success('Suar Bluetooth dimatikan.');
      }

      await device.startBleAdvertising();
      _emit(_state.copyWith(bleActive: true, busy: false));
      return const BeaconActionResult.success(
        'Suar Bluetooth aktif. Perangkat di sekitar dapat mendeteksi sinyal SIGAP-SOS.',
      );
    } on BeaconException catch (e) {
      _emit(_state.copyWith(busy: false, errorMessage: e.message));
      return BeaconActionResult.failure(
        e.message,
        needsAppSettings: e.needsAppSettings,
      );
    } catch (_) {
      const message = 'Suar Bluetooth gagal diaktifkan.';
      _emit(_state.copyWith(busy: false, errorMessage: message));
      return const BeaconActionResult.failure(message);
    }
  }

  /// Menyalakan/mematikan sirene akustik.
  Future<BeaconActionResult> toggleSiren() async {
    if (_state.busy) {
      return const BeaconActionResult.failure('Tunggu proses sebelumnya selesai.');
    }
    _emit(_state.copyWith(busy: true, clearError: true));

    try {
      if (_state.sirenActive) {
        await device.stopSiren();
        _emit(_state.copyWith(sirenActive: false, busy: false));
        return const BeaconActionResult.success('Sirene dimatikan.');
      }

      await device.startSiren();
      _emit(_state.copyWith(sirenActive: true, busy: false));
      return const BeaconActionResult.success(
        'Sirene aktif. Suara keras berulang membantu tim SAR menemukan lokasi Anda.',
      );
    } catch (e) {
      final message = e is BeaconException ? e.message : 'Sirene gagal diputar.';
      _emit(_state.copyWith(busy: false, errorMessage: message));
      return BeaconActionResult.failure(message);
    }
  }

  /// Menyalakan/mematikan strobo Morse.
  Future<BeaconActionResult> toggleStrobe() async {
    if (_state.strobeActive) {
      _strobeDriver?.stop();
      _strobeDriver = null;
      _emit(_state.copyWith(strobeActive: false));
      return const BeaconActionResult.success('Strobo Morse dimatikan.');
    }

    if (_state.torchCapability == BeaconCapability.noHardware ||
        _state.torchCapability == BeaconCapability.unsupported) {
      const message =
          'Perangkat ini tidak memiliki lampu kilat yang dapat dipakai sebagai strobo.';
      _emit(_state.copyWith(errorMessage: message));
      return const BeaconActionResult.failure(message);
    }

    _strobeDriver = MorseStrobeDriver(
      setTorch: device.setTorch,
      isCancelled: () => _disposed || !_state.strobeActive,
    );
    _emit(_state.copyWith(strobeActive: true, clearError: true));
    _strobeDriver!.start(_state.pattern);
    return BeaconActionResult.success(
      'Strobo ${_state.pattern.label} aktif (${_state.pattern.morseCode}).',
    );
  }

  /// Mengganti pola kedip; berlaku langsung bila strobo sedang menyala.
  Future<void> setPattern(MorsePattern pattern) async {
    if (_state.pattern == pattern) return;
    _emit(_state.copyWith(pattern: pattern));
    if (_state.strobeActive) {
      _strobeDriver?.start(pattern);
    }
  }

  /// Mematikan seluruh saluran bantuan sekaligus.
  ///
  /// Selalu berhasil secara UI walau salah satu plugin gagal, karena pengguna
  /// harus dapat menghentikan suar dalam situasi apa pun.
  Future<void> stopAll() async {
    _strobeDriver?.stop();
    _strobeDriver = null;
    final wasBle = _state.bleActive;
    final wasSiren = _state.sirenActive;

    _emit(_state.copyWith(
      bleActive: false,
      sirenActive: false,
      strobeActive: false,
      clearError: true,
    ));

    if (wasBle) await device.stopBleAdvertising();
    if (wasSiren) await device.stopSiren();
  }

  /// Membuka Pengaturan aplikasi untuk izin yang ditolak permanen.
  Future<bool> openAppSettings() => device.openAppSettings();

  @override
  void dispose() {
    _disposed = true;
    _strobeDriver?.stop();
    _strobeDriver = null;
    unawaited(device.stopBleAdvertising());
    unawaited(device.stopSiren());
    super.dispose();
  }

  void _emit(BeaconScreenState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }
}
