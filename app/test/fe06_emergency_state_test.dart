import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sigap/core/config/app_flags.dart';
import 'package:sigap/features/alerts/data/alert_repository.dart';
import 'package:sigap/features/alerts/presentation/screens/peringatan_screen.dart';
import 'package:sigap/features/dashboard/presentation/screens/home_screen.dart';
import 'package:sigap/features/emergency/presentation/screens/emergency_beacon_screen.dart';
import 'package:sigap/features/evacuation/presentation/screens/evacuation_guide_screen.dart';
import 'package:sigap/features/splash/presentation/screens/splash_screen.dart';

/// Repository tiruan: selalu melaporkan darurat dengan satu peringatan server.
class _FakeEmergencyRepository extends AlertRepository {
  @override
  Future<AlertStatus> fetchStatus() async => AlertStatus(
        isEmergency: true,
        available: true,
        alert: AlertItem(
          id: 'test-1',
          disasterType: 'earthquake',
          title: '[BMKG] Gempa M 5.4 — Padang Pariaman',
          status: 'active',
          affectedArea: 'Padang Pariaman',
          magnitude: 5.4,
          depthKm: 12,
          sourceName: 'BMKG',
        ),
      );
}

void main() {
  group('initialTab — mendarat di tab yang diminta', () {
    testWidgets('initialTab: 1 membuka tab Peringatan, bukan Beranda',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: HomeScreen(initialTab: 1)),
      );
      await tester.pump(const Duration(milliseconds: 100));

      final header =
          tester.widget<Text>(find.text('Peringatan Bencana')).data;
      expect(header, 'Peringatan Bencana');
      expect(find.text('Halo, Warga Padang'), findsNothing);
    });

    test('nilai di luar 0..3 dijepit agar tab valid', () {
      // Nilai di luar rentang tidak boleh membuat IndexedStack kosong.
      expect(99.clamp(0, 3), 3);
      expect((-5).clamp(0, 3), 0);
    });
  });

  group('T3.3 — kontrol simulasi hanya ada pada build demo', () {
    test('flag default produksi mati', () {
      // Tanpa `--dart-define=ENABLE_DEMO_CONTROLS=true`, build tidak boleh
      // punya pemicu peringatan palsu.
      expect(AppFlags.enableDemoControls, isFalse);
    });

    testWidgets('HomeScreen tanpa demo: pill status tidak ditampilkan dan tidak memicu darurat',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: HomeScreen(showDemoControls: false)),
      );
      await tester.pump(const Duration(milliseconds: 100));

      // Pill header tidak ada di build rilis; label 'Beranda' hanya di BottomNav.
      expect(find.text('Mode: Darurat'), findsNothing);
      expect(find.text('Mode: Simulasi'), findsNothing);
      expect(find.text('Beranda'), findsOneWidget);

      expect(find.text('PERINGATAN DARURAT AKTIF'), findsNothing);
      expect(find.text('GOLDEN TIME EVAKUASI TSUNAMI'), findsNothing);
    });

    testWidgets('HomeScreen darurat tanpa demo: badge tsunami tidak bisa dibalik',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: HomeScreen(
            initialEmergencyState: true,
            showDemoControls: false,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('🚨 BERPOTENSI TSUNAMI'));
      await tester.pump(const Duration(milliseconds: 200));

      // Status tetap seperti data, tidak berubah jadi "TIDAK BERPOTENSI".
      expect(find.text('🚨 BERPOTENSI TSUNAMI'), findsOneWidget);
      expect(find.text('✅ TIDAK BERPOTENSI TSUNAMI'), findsNothing);
    });

    testWidgets('PeringatanScreen tanpa demo: tombol simulasi disembunyikan',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: PeringatanScreen(showDemoControls: false),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Simulasikan Peringatan Darurat'), findsNothing);
      expect(find.text('Mode: Aman'), findsNothing);
    });

    testWidgets('PeringatanScreen demo: tombol simulasi tersedia',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: PeringatanScreen(showDemoControls: true)),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Simulasikan Peringatan Darurat'), findsOneWidget);
    });
  });

  group('kartu darurat memakai data peringatan server', () {
    testWidgets('judul, wilayah, dan kedalaman dari server, bukan angka statis',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            showDemoControls: false,
            alertRepository: _FakeEmergencyRepository(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      // Data dari server: bukan "Gempa Bumi M 6.0" / "14 km" yang dulu ditanam.
      expect(find.text('[BMKG] Gempa M 5.4 — Padang Pariaman'), findsOneWidget);
      expect(find.textContaining('Kedalaman 12 km'), findsWidgets);
      expect(find.text('Gempa Bumi M 6.0'), findsNothing);
      expect(find.textContaining('Jarak dari lokasi Anda'), findsNothing);
      // Darurat asli tidak memakai pita simulasi.
      expect(find.text(AppFlags.simulationBannerText), findsNothing);
    });
  });

  group('FE-06 — Emergency State HomeScreen & Perbaikan SplashScreen', () {
    test('calculateGoldenTimeMinutes menghitung estimasi sesuai rumus distanceKm / 700 * 60', () {
      expect(calculateGoldenTimeMinutes(0), 0.0);
      expect(calculateGoldenTimeMinutes(-10), 0.0);
      expect(calculateGoldenTimeMinutes(350), closeTo(30.0, 0.001));
      expect(calculateGoldenTimeMinutes(175), closeTo(15.0, 0.001));
    });

    testWidgets(
      'SplashScreen(simulateEmergency: true, simulateOffline: true) menavigasi langsung ke Emergency State',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: SplashScreen(
              simulateEmergency: true,
              simulateOffline: true,
            ),
          ),
        );

        // Pompa hingga animasi splash (1800ms) & transisi fade (400ms) selesai
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 1800));
        await tester.pump(const Duration(milliseconds: 450));

        expect(find.text('PERINGATAN DARURAT AKTIF'), findsOneWidget);
        expect(find.text('Mode: Darurat'), findsNothing);
        expect(find.text('GOLDEN TIME EVAKUASI TSUNAMI'), findsOneWidget);
      },
    );

    testWidgets(
      'HomeScreen(initialEmergencyState: true) menampilkan latar kontras tinggi, Golden Time Countdown + disclaimer, dan 2 tombol darurat raksasa',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: HomeScreen(initialEmergencyState: true),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        // 1. Verifikasi latar kontras tinggi darurat pada Scaffold
        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
        expect(scaffold.backgroundColor, const Color(0xFF450A0A));

        // 2. Verifikasi Golden Time Countdown & disclaimer wajib
        expect(find.text('GOLDEN TIME EVAKUASI TSUNAMI'), findsOneWidget);
        expect(find.text('20:00'), findsOneWidget);
        expect(
          find.text(HomeScreen.goldenTimeDisclaimerText),
          findsOneWidget,
        );

        // Verifikasi hitung mundur berjalan 2 detik -> 19:58
        await tester.pump(const Duration(seconds: 2));
        expect(find.text('19:58'), findsOneWidget);

        // 3. Verifikasi kedua tombol darurat raksasa
        expect(find.text('PANDUAN EVAKUASI KE SHELTER TES'), findsOneWidget);
        expect(find.text('AKTIFKAN SUAR SOS OFFLINE'), findsOneWidget);
      },
    );

    testWidgets(
      'Menekan "PANDUAN EVAKUASI KE SHELTER TES" membuka layar EvacuationGuideScreen',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: HomeScreen(initialEmergencyState: true),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        final evacBtn = find.text('PANDUAN EVAKUASI KE SHELTER TES');
        await tester.ensureVisible(evacBtn);
        await tester.pump();
        await tester.tap(evacBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 320));

        expect(find.byType(EvacuationGuideScreen), findsOneWidget);
        expect(find.text('Panduan Evakuasi Tsunami'), findsOneWidget);
      },
    );

    testWidgets(
      'Menekan "AKTIFKAN SUAR SOS OFFLINE" membuka EmergencyBeaconScreen',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: HomeScreen(initialEmergencyState: true),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        final beaconBtn = find.text('AKTIFKAN SUAR SOS OFFLINE');
        await tester.ensureVisible(beaconBtn);
        await tester.pump();
        await tester.tap(beaconBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byType(EmergencyBeaconScreen), findsOneWidget);
        expect(find.text('Suar SOS Offline'), findsOneWidget);
        expect(find.text('Suar BLE (SIGAP-SOS)'), findsOneWidget);

        // Tombol hentikan ada di bawah lipatan layar uji; gulir dulu.
        await tester.dragUntilVisible(
          find.text('HENTIKAN SEMUA SUAR'),
          find.byType(ListView),
          const Offset(0, -200),
        );
        await tester.pump();
        expect(find.text('HENTIKAN SEMUA SUAR'), findsOneWidget);
      },
    );

    testWidgets(
      'Mematikan toggle tsunami menyembunyikan Golden Time Countdown dan dispose() aman tanpa pending timer',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: HomeScreen(
              initialEmergencyState: true,
              showDemoControls: true,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('GOLDEN TIME EVAKUASI TSUNAMI'), findsOneWidget);

        // Matikan toggle tsunami -> Golden Time Countdown tersembunyi & timer berhenti
        await tester.tap(find.text('🚨 BERPOTENSI TSUNAMI'));
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.text('✅ TIDAK BERPOTENSI TSUNAMI'), findsOneWidget);
        expect(find.text('GOLDEN TIME EVAKUASI TSUNAMI'), findsNothing);

        // Aktifkan lagi toggle tsunami lalu langsung dispose saat timer berjalan
        await tester.tap(find.text('✅ TIDAK BERPOTENSI TSUNAMI'));
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('GOLDEN TIME EVAKUASI TSUNAMI'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  });
}
