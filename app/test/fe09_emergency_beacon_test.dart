import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:sigap/core/services/alert_audio_service.dart';
import 'package:sigap/features/emergency/domain/beacon_models.dart';
import 'package:sigap/features/emergency/presentation/emergency_beacon_controller.dart';

/// Perangkat palsu: mencatat aksi tanpa menyentuh plugin native.
class FakeBeaconDevice implements EmergencyBeaconDevice {
  BeaconCapability bleCapability;
  BeaconCapability torchCapability;
  bool throwOnStartBle;
  bool throwOnSiren;
  bool openedSettings = false;

  bool bleAdvertising = false;
  bool sirenRunning = false;
  final List<bool> torchStates = <bool>[];

  FakeBeaconDevice({
    this.bleCapability = BeaconCapability.supported,
    this.torchCapability = BeaconCapability.supported,
    this.throwOnStartBle = false,
    this.throwOnSiren = false,
  });

  @override
  Future<BeaconCapability> checkBleCapability() async => bleCapability;

  @override
  Future<BeaconCapability> checkTorchCapability() async => torchCapability;

  @override
  Future<void> startBleAdvertising() async {
    if (throwOnStartBle) {
      throw const BeaconException('Bluetooth mati.');
    }
    bleAdvertising = true;
  }

  @override
  Future<void> stopBleAdvertising() async => bleAdvertising = false;

  @override
  Future<void> setTorch(bool on) async => torchStates.add(on);

  @override
  Future<void> startSiren() async {
    if (throwOnSiren) throw const BeaconException('Sirene gagal.');
    sirenRunning = true;
  }

  @override
  Future<void> stopSiren() async => sirenRunning = false;

  @override
  Future<bool> openAppSettings() async {
    openedSettings = true;
    return true;
  }
}

void main() {
  group('EmergencyBeaconController', () {
    test('toggle BLE menyalakan lalu mematikan iklan', () async {
      final device = FakeBeaconDevice();
      final controller = EmergencyBeaconController(device: device);
      await controller.initialize();

      final onResult = await controller.toggleBle();
      expect(onResult.ok, isTrue);
      expect(controller.state.bleActive, isTrue);
      expect(device.bleAdvertising, isTrue);

      final offResult = await controller.toggleBle();
      expect(offResult.ok, isTrue);
      expect(controller.state.bleActive, isFalse);
      expect(device.bleAdvertising, isFalse);

      controller.dispose();
    });

    test('kegagalan BLE memunculkan pesan galat tanpa mengaktifkan status', () async {
      final device = FakeBeaconDevice(throwOnStartBle: true);
      final controller = EmergencyBeaconController(device: device);
      await controller.initialize();

      final result = await controller.toggleBle();
      expect(result.ok, isFalse);
      expect(result.message, 'Bluetooth mati.');
      expect(controller.state.bleActive, isFalse);
      expect(controller.state.errorMessage, 'Bluetooth mati.');

      controller.dispose();
    });

    test('sirene gagal tidak meninggalkan status aktif', () async {
      final device = FakeBeaconDevice(throwOnSiren: true);
      final controller = EmergencyBeaconController(device: device);

      final result = await controller.toggleSiren();
      expect(result.ok, isFalse);
      expect(controller.state.sirenActive, isFalse);
    });

    test('strobo menolak perangkat tanpa lampu kilat', () async {
      final device = FakeBeaconDevice(
        torchCapability: BeaconCapability.noHardware,
      );
      final controller = EmergencyBeaconController(device: device);
      await controller.initialize();

      final result = await controller.toggleStrobe();
      expect(result.ok, isFalse);
      expect(result.message, contains('tidak memiliki lampu kilat'));
      expect(controller.state.strobeActive, isFalse);
      expect(device.torchStates, isEmpty);
    });

    test('strobo menyala lalu padam dengan lampu dimatikan di akhir', () async {
      final device = FakeBeaconDevice();
      final controller = EmergencyBeaconController(device: device);
      await controller.initialize();

      await controller.toggleStrobe();
      expect(controller.state.strobeActive, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(device.torchStates, isNotEmpty);

      await controller.toggleStrobe();
      expect(controller.state.strobeActive, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(device.torchStates.last, isFalse);

      controller.dispose();
    });

    test('stopAll mematikan semua saluran sekaligus', () async {
      final device = FakeBeaconDevice();
      final controller = EmergencyBeaconController(device: device);
      await controller.initialize();
      await controller.toggleBle();
      await controller.toggleSiren();
      expect(controller.state.activeChannelCount, 2);

      await controller.stopAll();
      expect(controller.state.anyActive, isFalse);
      expect(device.bleAdvertising, isFalse);
      expect(device.sirenRunning, isFalse);

      controller.dispose();
    });

    test('initialize mencatat kemampuan perangkat untuk UI', () async {
      final device = FakeBeaconDevice(
        bleCapability: BeaconCapability.permissionPermanentlyDenied,
        torchCapability: BeaconCapability.noHardware,
      );
      final controller = EmergencyBeaconController(device: device);
      await controller.initialize();

      expect(
        controller.state.bleCapability,
        BeaconCapability.permissionPermanentlyDenied,
      );
      expect(controller.state.torchCapability, BeaconCapability.noHardware);
    });
  });

  group('MorseTimeline', () {
    test('SOS menghasilkan pola titik-titik-titik, garis-garis-garis', () {
      final timeline = MorseTimeline.build(MorsePattern.sos);

      final onDurations = timeline
          .where((step) => step.on)
          .map((step) => step.duration.inMilliseconds)
          .toList();

      // 3 titik (1 unit) + 3 garis (3 unit) + 3 titik (1 unit).
      expect(onDurations.length, 9);
      expect(onDurations.take(3), everyElement(220));
      expect(onDurations.skip(3).take(3), everyElement(660));
      expect(onDurations.skip(6), everyElement(220));
    });

    test('siklus selalu berakhir dengan lampu mati agar tidak menyala terus', () {
      for (final pattern in MorsePattern.values) {
        final timeline = MorseTimeline.build(pattern);
        expect(timeline.last.on, isFalse);
      }
    });

    test('MorseStrobeDriver berhenti total saat dibatalkan', () async {
      var cancelled = false;
      final states = <bool>[];
      final driver = MorseStrobeDriver(
        setTorch: (on) async => states.add(on),
        isCancelled: () => cancelled,
      );

      driver.start(MorsePattern.sos);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      cancelled = true;
      driver.stop();
      final countAfterStop = states.length;
      await Future<void>.delayed(const Duration(milliseconds: 120));

      expect(states.length, countAfterStop);
      expect(states.contains(true), isTrue);
    });
  });

  group('AlertAudioService WAV synthesis', () {
    test('buildSirenWav dan buildAlertChimeWav menghasilkan header RIFF/WAVE valid', () {
      final siren = AlertAudioService.buildSirenWav();
      final chime = AlertAudioService.buildAlertChimeWav();

      expect(siren.length, greaterThan(44));
      expect(ascii.decode(siren.sublist(0, 4)), 'RIFF');
      expect(ascii.decode(siren.sublist(8, 12)), 'WAVE');

      expect(chime.length, greaterThan(44));
      expect(ascii.decode(chime.sublist(0, 4)), 'RIFF');
      expect(ascii.decode(chime.sublist(8, 12)), 'WAVE');
    });
  });
}
