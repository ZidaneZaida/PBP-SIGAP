/// Implementasi [EmergencyBeaconDevice] memakai plugin native.
///
/// Semua kegagalan plugin dinormalisasi menjadi [BeaconException] supaya layar
/// dapat menampilkan pesan yang bisa ditindaklanjuti, bukan stack trace.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_ble_peripheral/flutter_ble_peripheral.dart';
import 'package:torch_light/torch_light.dart';

import '../domain/beacon_models.dart';



class DefaultEmergencyBeaconDevice implements EmergencyBeaconDevice {
  static final DefaultEmergencyBeaconDevice instance =
      DefaultEmergencyBeaconDevice();

  final FlutterBlePeripheral _peripheral;
  final AudioPlayer _player;

  /// Byte WAV sirene dibuat sekali lalu dipakai ulang.
  Uint8List? _sirenBytes;

  DefaultEmergencyBeaconDevice({
    FlutterBlePeripheral? peripheral,
    AudioPlayer? player,
  })  : _peripheral = peripheral ?? FlutterBlePeripheral(),
        _player = player ?? AudioPlayer();

  @override
  Future<BeaconCapability> checkBleCapability() async {
    try {
      final supported = await _peripheral.isSupported;
      if (!supported) return BeaconCapability.unsupported;

      final permission = await _peripheral.hasPermission();
      switch (permission) {
        case PeripheralBluetoothState.granted:
        case PeripheralBluetoothState.ready:
        case PeripheralBluetoothState.limited:
          return BeaconCapability.supported;
        case PeripheralBluetoothState.permanentlyDenied:
        case PeripheralBluetoothState.restricted:
          return BeaconCapability.permissionPermanentlyDenied;
        case PeripheralBluetoothState.turnedOff:
          return BeaconCapability.unsupported;
        default:
          return BeaconCapability.permissionDenied;
      }
    } catch (e) {
      debugPrint('Pemeriksaan dukungan BLE gagal: $e');
      return BeaconCapability.unsupported;
    }
  }

  @override
  Future<void> startBleAdvertising() async {
    try {
      final state = await _peripheral.start(
        advertiseData: const AdvertiseDataCore(
          serviceUuid: BeaconConfig.serviceUuid,
          localName: BeaconConfig.localName,
        ),
      );
      if (state != PeripheralBluetoothState.ready) {
        throw BeaconException(_describeState(state));
      }
    } on BeaconException {
      rethrow;
    } on Exception catch (e) {
      debugPrint('Gagal memulai BLE advertising: $e');
      throw const BeaconException(
        'Suar Bluetooth tidak dapat diaktifkan di perangkat ini.',
      );
    }
  }

  @override
  Future<void> stopBleAdvertising() async {
    try {
      await _peripheral.stop();
    } catch (e) {
      // Mematikan suar tidak boleh melempar: pengguna harus selalu bisa
      // menghentikan pemancaran, bahkan bila radio sudah mati.
      debugPrint('Gagal menghentikan BLE advertising: $e');
    }
  }

  @override
  Future<BeaconCapability> checkTorchCapability() async {
    try {
      final available = await TorchLight.isTorchAvailable();
      return available ? BeaconCapability.supported : BeaconCapability.noHardware;
    } catch (e) {
      debugPrint('Pemeriksaan lampu kilat gagal: $e');
      return BeaconCapability.noHardware;
    }
  }

  @override
  Future<void> setTorch(bool on) async {
    try {
      if (on) {
        await TorchLight.enableTorch();
      } else {
        await TorchLight.disableTorch();
      }
    } catch (e) {
      debugPrint('Gagal mengubah status lampu kilat: $e');
      throw const BeaconException(
        'Lampu kilat tidak dapat dikendalikan saat ini.',
      );
    }
  }

  @override
  Future<void> startSiren() async {
    try {
      _sirenBytes ??= _buildSirenWav();
      await _player.setReleaseMode(ReleaseMode.loop);
      await _player.setVolume(1);
      await _player.play(BytesSource(_sirenBytes!, mimeType: 'audio/wav'));
    } catch (e) {
      debugPrint('Gagal memutar sirene: $e');
      throw const BeaconException(
        'Sirene tidak dapat diputar. Periksa volume dan mode senyap perangkat.',
      );
    }
  }

  @override
  Future<void> stopSiren() async {
    try {
      await _player.stop();
    } catch (e) {
      debugPrint('Gagal menghentikan sirene: $e');
    }
  }

  @override
  Future<bool> openAppSettings() async {
    try {
      await _peripheral.openAppSettings();
      return true;
    } catch (e) {
      debugPrint('Gagal membuka Pengaturan aplikasi: $e');
      return false;
    }
  }

  /// Pesan manusiawi untuk status BLE yang tidak bisa dipakai.
  static String _describeState(PeripheralBluetoothState state) {
    switch (state) {
      case PeripheralBluetoothState.denied:
        return 'Izin Bluetooth belum diberikan. Izinkan akses Bluetooth untuk memancarkan suar.';
      case PeripheralBluetoothState.permanentlyDenied:
      case PeripheralBluetoothState.restricted:
        return 'Izin Bluetooth ditolak permanen. Buka Pengaturan aplikasi untuk mengaktifkannya.';
      case PeripheralBluetoothState.turnedOff:
        return 'Bluetooth perangkat sedang mati. Nyalakan Bluetooth lalu coba lagi.';
      case PeripheralBluetoothState.unsupported:
        return 'Perangkat ini tidak mendukung pemancaran sinyal Bluetooth.';
      default:
        return 'Suar Bluetooth belum siap. Coba lagi beberapa saat.';
    }
  }

  /// Membuat nada sirene WAV 16-bit mono di memori.
  ///
  /// Dibangkitkan saat runtime alih-alih dibundel sebagai berkas audio, sehingga
  /// tidak menambah ukuran APK dan tidak bergantung pada lisensi audio pihak
  /// ketiga. Nada diberi *fade in/out* singkat agar tidak menimbulkan klik.
  static Uint8List _buildSirenWav() {
    const sampleRate = 22050;
    final totalSamples =
        (sampleRate * BeaconConfig.sirenCycleSeconds).round();
    final fadeSamples = (sampleRate * 0.02).round();
    final data = ByteData(44 + totalSamples * 2);

    void writeAscii(int offset, String text) {
      for (var i = 0; i < text.length; i++) {
        data.setUint8(offset + i, text.codeUnitAt(i));
      }
    }

    // Header WAV (PCM 16-bit mono).
    writeAscii(0, 'RIFF');
    data.setUint32(4, 36 + totalSamples * 2, Endian.little);
    writeAscii(8, 'WAVEfmt ');
    data.setUint32(16, 16, Endian.little);
    data.setUint16(20, 1, Endian.little);
    data.setUint16(22, 1, Endian.little);
    data.setUint32(24, sampleRate, Endian.little);
    data.setUint32(28, sampleRate * 2, Endian.little);
    data.setUint16(32, 2, Endian.little);
    data.setUint16(34, 16, Endian.little);
    writeAscii(36, 'data');
    data.setUint32(40, totalSamples * 2, Endian.little);

    for (var i = 0; i < totalSamples; i++) {
      // Envelope: naik-turun halus di tepi agar tidak ada klik.
      var envelope = 1.0;
      if (i < fadeSamples) {
        envelope = i / fadeSamples;
      } else if (i > totalSamples - fadeSamples) {
        envelope = (totalSamples - i) / fadeSamples;
      }
      final t = i / sampleRate;
      final sample =
          math.sin(2 * math.pi * BeaconConfig.sirenFrequencyHz * t) * envelope;
      data.setInt16(44 + i * 2, (sample * 32000).round(), Endian.little);
    }

    return data.buffer.asUint8List();
  }
}
