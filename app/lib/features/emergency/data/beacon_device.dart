/// Implementasi [EmergencyBeaconDevice] memakai plugin native.
///
/// Semua kegagalan plugin dinormalisasi menjadi [BeaconException] supaya layar
/// dapat menampilkan pesan yang bisa ditindaklanjuti, bukan stack trace.
library;

import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_ble_peripheral/flutter_ble_peripheral.dart';
import 'package:torch_light/torch_light.dart';

import '../../../core/services/alert_audio_service.dart';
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
      _sirenBytes ??= AlertAudioService.buildSirenWav();
      await AlertAudioService.playAlarmWav(
        _player,
        _sirenBytes!,
        'sigap_siren_v2.wav',
        releaseMode: ReleaseMode.loop,
      );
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
}
