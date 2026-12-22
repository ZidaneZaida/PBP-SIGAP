import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sigap/features/auth/presentation/screens/login_screen.dart';
import 'package:sigap/features/landing/presentation/screens/web_landing_screen.dart';

void main() {
  testWidgets(
    'WebLandingScreen renders on desktop and navigates to LoginScreen',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(const MaterialApp(home: WebLandingScreen()));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Satu tempat untuk pantau gempa, cek shelter tsunami, dan pastikan kabar keluarga.',
        ),
        findsOneWidget,
      );
      expect(find.text('Pantau BMKG & Peringatan Dini'), findsOneWidget);
      expect(find.text('Peta Siaga & Shelter Evakuasi'), findsOneWidget);
      expect(find.text('SIGAP-Vision (AI On-Device)'), findsOneWidget);
      expect(find.text('Grup Keluarga & Suar SOS'), findsOneWidget);
      expect(find.text('Panel Petugas BPBD (Kirim Alert FCM)'), findsOneWidget);

      await tester.tap(find.text('Masuk ke Aplikasi Web'));
      await tester.pumpAndSettle();

      expect(find.byType(LoginScreen), findsOneWidget);
    },
  );

  testWidgets('WebLandingScreen renders cleanly on narrow mobile viewport', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(const MaterialApp(home: WebLandingScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Masuk'), findsOneWidget);
    expect(find.text('Unduh APK Android (v1.0.0)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
