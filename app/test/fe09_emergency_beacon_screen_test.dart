import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sigap/features/emergency/domain/beacon_models.dart';
import 'package:sigap/features/emergency/presentation/screens/emergency_beacon_screen.dart';

import 'fe09_emergency_beacon_test.dart' show FakeBeaconDevice;

void main() {
  Widget wrap(Widget child) => MaterialApp(home: child);

  // Layar suar lebih tinggi dari viewport uji bawaan (800x600) sehingga
  // kartu ketiga & catatan keselamatan perlu ruang ekstra.
  Future<void> pumpScreen(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(wrap(child));
    await tester.pump();
  }

  /// Menekan tombol yang memicu dialog penjelasan izin Bluetooth.
  Future<void> tapAllowBle(WidgetTester tester) async {
    await tester.tap(find.text('AKTIFKAN').first);
    await tester.pumpAndSettle();
    if (find.text('Izinkan').evaluate().isNotEmpty) {
      await tester.tap(find.text('Izinkan'));
      await tester.pumpAndSettle();
    }
  }

  testWidgets('layar menampilkan tiga saluran suar dan status awal', (
    tester,
  ) async {
    final device = FakeBeaconDevice();
    await pumpScreen(
      tester,
      EmergencyBeaconScreen(
        device: device,
        lastLocation: const BeaconLastLocation(-0.9492, 100.3542),
      ),
    );

    expect(find.text('Suar SOS Offline'), findsOneWidget);
    expect(find.text('Suar BLE (SIGAP-SOS)'), findsOneWidget);
    expect(find.text('Sirene Akustik'), findsOneWidget);
    expect(find.text('Strobo Morse'), findsOneWidget);
    expect(find.text('Suar belum aktif'), findsOneWidget);
    expect(find.textContaining('-0.94920'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('mengaktifkan BLE mengubah banner status menjadi aktif', (
    tester,
  ) async {
    final device = FakeBeaconDevice();
    await pumpScreen(
      tester,
      EmergencyBeaconScreen(
        device: device,
        lastLocation: const BeaconLastLocation(-0.9492, 100.3542),
      ),
    );

    await tapAllowBle(tester);
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('1 saluran suar aktif'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('perangkat tanpa lampu kilat menonaktifkan tombol strobo', (
    tester,
  ) async {
    final device = FakeBeaconDevice(
      torchCapability: BeaconCapability.noHardware,
    );
    await pumpScreen(
      tester,
      EmergencyBeaconScreen(
        device: device,
        lastLocation: const BeaconLastLocation(-0.9492, 100.3542),
      ),
    );

    expect(find.text('TIDAK DIDUKUNG PERANGKAT'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('menutup layar mematikan suar yang masih aktif', (tester) async {
    final device = FakeBeaconDevice();
    await pumpScreen(
      tester,
      EmergencyBeaconScreen(
        device: device,
        lastLocation: const BeaconLastLocation(-0.9492, 100.3542),
      ),
    );
    await tapAllowBle(tester);
    expect(device.bleAdvertising, isTrue);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 50));

    expect(device.bleAdvertising, isFalse);
  });
}
