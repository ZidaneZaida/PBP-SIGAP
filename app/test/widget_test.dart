import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sigap/core/network/api_client.dart';
import 'package:sigap/core/network/token_manager.dart';
import 'package:sigap/core/storage/secure_kv_store.dart';
import 'package:sigap/features/auth/data/auth_service.dart';
import 'package:sigap/main.dart';
import 'package:sigap/features/alerts/presentation/screens/alerts_screen.dart';
import 'package:sigap/features/dashboard/presentation/screens/dashboard_screen.dart';
import 'package:sigap/features/family/presentation/screens/family_assistance_screen.dart';
import 'package:sigap/features/map/presentation/screens/risk_map_screen.dart';
import 'package:sigap/features/settings/presentation/screens/settings_screen.dart';
import 'package:sigap/features/profile/presentation/screens/profile_screen.dart';
import 'package:sigap/widgets/location_picker.dart';

import 'package:sigap/features/alerts/data/alert_repository.dart';
import 'package:sigap/features/splash/presentation/screens/splash_screen.dart';
import 'package:sigap/features/auth/presentation/screens/login_screen.dart';
import 'package:sigap/features/auth/presentation/screens/register_screen.dart';

/// Repository tiruan yang selalu gagal dimuat, tanpa menyentuh jaringan.
///
/// Dipakai untuk memastikan UI menampilkan "belum dapat diperbarui" dan
/// tidak pernah mengklaim kondisi aman saat sumber tidak tersedia.
class _UnavailableAlertRepository extends AlertRepository {
  @override
  Future<AlertFeed> fetchFeed() async => AlertFeed.unavailable;
}

void main() {
  testWidgets('Lonceng Beranda membuka daftar peringatan', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
    await tester.tap(find.byTooltip('Notifikasi bencana'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Peringatan Bencana'), findsOneWidget);
    expect(find.text('🚨 Info Bencana'), findsOneWidget);
  });

  testWidgets(
    'Splash screen loads properly with clean minimalist design and text',
    (WidgetTester tester) async {
      await tester.pumpWidget(const SigapApp());

      // Verifikasi branding tengah: Logo, Judul, Tagline, dan Teks kecil
      expect(find.text('SIGAP'), findsOneWidget);
      expect(find.text('Siaga Bencana Kota Padang'), findsOneWidget);
      expect(find.text('Alam • Kota • Kesiapsiagaan'), findsOneWidget);

      // Verifikasi satu baris teks tipis di bawah
      expect(
        find.text('Memeriksa peringatan BMKG & lokasi GPS...'),
        findsOneWidget,
      );

      // Pastikan kotak diagnostik, kartu nomor 1-5, dan tombol-tombol TIDAK ADA di layar
      expect(find.text('DIAGNOSTIK SISTEM SIGAP'), findsNothing);
      expect(find.text('(1) Koneksi Internet'), findsNothing);
      expect(find.text('(2) Cache & Data Lokal'), findsNothing);
      expect(find.text('(3) Lokasi GPS Wilayah'), findsNothing);
      expect(find.text('(4) Peringatan BMKG/BPBD'), findsNothing);
      expect(find.text('(5) Penentuan Rute Aplikasi'), findsNothing);
      expect(find.text('Akses Cepat Tanpa Login'), findsNothing);
      expect(find.text('Lewati'), findsNothing);
      expect(find.text('BUKA BERANDA DARURAT SEKARANG'), findsNothing);
    },
  );

  testWidgets('Splash screen auto-navigates on completion callback', (
    WidgetTester tester,
  ) async {
    bool initialized = false;
    await tester.pumpWidget(
      MaterialApp(
        home: SplashScreen(
          onInitializationComplete: () {
            initialized = true;
          },
        ),
      ),
    );

    // Pompa durasi hingga animasi loading selesai (1800ms)
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 1900));

    expect(initialized, isTrue);
  });

  testWidgets(
    'LoginScreen loads properly with clean UI, form, and emergency bypass button',
    (WidgetTester tester) async {
      await tester.pumpWidget(const MaterialApp(home: LoginScreen()));

      // Header
      expect(find.text('Selamat Datang di SIGAP'), findsOneWidget);
      expect(
        find.text('Masuk untuk memantau kondisi Padang dan keluarga.'),
        findsOneWidget,
      );

      // Form
      expect(find.text('Email'), findsOneWidget);
      expect(find.text('Email atau Nomor HP'), findsNothing);
      expect(find.text('Kata Sandi'), findsOneWidget);
      expect(find.text('Lupa kata sandi?'), findsOneWidget);

      // Tombol Aksi
      expect(find.text('MASUK'), findsOneWidget);
      expect(find.text('Masuk dengan Google'), findsNothing);

      // Navigasi Bawah
      expect(find.text('Belum punya akun SIGAP? '), findsOneWidget);
      expect(find.text('Daftar di sini'), findsOneWidget);

      // Tombol Footer Bypass Darurat
      expect(find.text('🚨 MASUK TANPA AKUN (MODE DARURAT)'), findsOneWidget);
    },
  );

  testWidgets(
    'RegisterScreen loads properly with clean UI, HP darurat, checkbox, and emergency bypass button',
    (WidgetTester tester) async {
      await tester.pumpWidget(const MaterialApp(home: RegisterScreen()));

      // Header
      expect(find.text('Buat Akun SIGAP'), findsOneWidget);
      expect(
        find.text('Satu akun untuk melindungi Anda dan keluarga.'),
        findsOneWidget,
      );

      // Form
      expect(find.text('Nama Lengkap'), findsOneWidget);
      expect(find.text('Nomor HP / WhatsApp'), findsOneWidget);
      expect(find.text('Wajib untuk darurat'), findsOneWidget);
      expect(find.text('Email'), findsOneWidget);
      expect(find.text('Kata Sandi'), findsOneWidget);

      // Checkbox Persetujuan
      expect(
        find.text(
          'Saya setuju dengan Syarat & Ketentuan serta Kebijakan Privasi data lokasi.',
        ),
        findsOneWidget,
      );
      expect(find.text('Baca Syarat & Ketentuan'), findsOneWidget);
      expect(find.text('Baca Kebijakan Privasi'), findsOneWidget);

      // Tombol Aksi
      expect(find.text('BUAT AKUN'), findsOneWidget);
      expect(find.text('Daftar dengan Google'), findsNothing);

      // Navigasi Bawah
      expect(find.text('Sudah punya akun? '), findsOneWidget);
      expect(find.text('Masuk di sini'), findsOneWidget);

      // Tombol Footer Bypass Darurat
      expect(find.text('🚨 MASUK TANPA AKUN (MODE DARURAT)'), findsOneWidget);
    },
  );

  testWidgets(
    'Modal Lupa Kata Sandi memvalidasi email dan memanggil endpoint reset',
    (WidgetTester tester) async {
      var calls = 0;
      final mock = MockClient((request) async {
        calls += 1;
        return http.Response(
          jsonEncode({'status': 'success', 'message': 'ok'}),
          200,
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          home: LoginScreen(
            authService: AuthService(api: ApiClient.forTest(mock)),
          ),
        ),
      );

      await tester.tap(find.text('Lupa kata sandi?'));
      await tester.pumpAndSettle();

      expect(find.text('Pemulihan Kata Sandi'), findsOneWidget);
      expect(find.text('Email terdaftar'), findsOneWidget);

      // Email tidak valid ditolak dan tidak memanggil server.
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Email terdaftar'),
        'bukan-email',
      );
      await tester.tap(find.text('KIRIM TAUTAN PEMULIHAN'));
      await tester.pump();
      expect(find.text('Format email tidak valid'), findsOneWidget);
      expect(calls, 0);

      // Email valid memanggil server dan menampilkan pesan netral.
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Email terdaftar'),
        'warga@example.com',
      );
      await tester.tap(find.text('KIRIM TAUTAN PEMULIHAN'));
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(
        find.text(
          'Jika email terdaftar, tautan pemulihan telah dikirim. Periksa kotak masuk atau folder spam.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'PeringatanScreen / AlertsScreen loads with Sticky Header, TabBar, Dynamic State, and Buku Saku',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: AlertsScreen(
            alertRepository: _UnavailableAlertRepository(),
            showDemoControls: true,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      // 1. ATURAN GLOBAL: Sticky Header & Bottom Navigation Bar (Tab Peringatan Aktif)
      expect(find.text('Peringatan Bencana'), findsOneWidget);
      expect(find.text('Beranda'), findsOneWidget);
      expect(find.text('Peringatan'), findsOneWidget);
      expect(find.text('Peta Siaga'), findsOneWidget);
      expect(find.text('Keluarga'), findsOneWidget);

      // 2. TABBAR MELINTANG DENGAN 2 MENU
      expect(find.text('🚨 Info Bencana'), findsOneWidget);
      expect(find.text('📖 Buku Saku'), findsOneWidget);

      // 3. TAB 1: SUMBER GAGAL -> harus "belum dapat diperbarui", BUKAN "aman".
      //    Repository tiruan mengembalikan AlertFeed.unavailable agar test tidak
      //    bergantung pada jaringan.
      expect(
        find.text('Status peringatan belum dapat diperbarui'),
        findsOneWidget,
      );
      expect(find.text('Riwayat 30 Hari Terakhir'), findsOneWidget);
      expect(find.text('Riwayat tidak dapat dimuat.'), findsOneWidget);
      expect(find.text('Kondisi Aman Terkendali'), findsNothing);

      // 4. TAB 1: TOMBOL SIMULASI tetap memindahkan mode darurat/aman,
      //    tetapi kartu peringatan TIDAK lagi berisi gempa statis.
      await tester.tap(find.text('Simulasikan Peringatan Darurat'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Gempa Bumi M 6.0'), findsNothing);

      // 5. TAB 2: UJI BUKU SAKU (Offline Guide & BukuSakuSheet TTS Modal)
      await tester.tap(find.text('📖 Buku Saku'));
      await tester.pump(const Duration(milliseconds: 200));

      // Verifikasi BukuSakuSheet Modal Bottom Sheet (tanpa tombol TTS Bacakan)
      expect(find.text('Buku Saku Darurat'), findsOneWidget);
      expect(find.text('Panduan Gempa'), findsOneWidget);
      expect(find.text('Panduan Tsunami'), findsOneWidget);
      expect(find.byIcon(Icons.volume_up), findsNothing);

      // Tutup BukuSakuSheet
      Navigator.of(tester.element(find.text('Buku Saku Darurat'))).pop();
      await tester.pump(const Duration(milliseconds: 300));

      // Verifikasi 4 Panduan Edukasi Sederhana
      expect(find.text('Panduan Saat Gempa'), findsOneWidget);
      expect(find.text('Panduan Evakuasi Tsunami'), findsOneWidget);
      expect(find.text('Saat Terjadi Banjir'), findsOneWidget);
      expect(find.text('Checklist Tas Siaga'), findsOneWidget);

      // Buka Salah Satu Panduan
      await tester.tap(find.text('Panduan Saat Gempa'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('SAYA MENGERTI'), findsOneWidget);

      // Tutup Modal
      await tester.tap(find.byIcon(Icons.close_rounded), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 200));
    },
  );

  testWidgets('Family & Assistance screen loads properly with all sections', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: FamilyAssistanceScreen()));
    await tester.pump(const Duration(milliseconds: 200));

    // Verify Header & Status Bar
    expect(find.text('Pantauan Keluarga'), findsOneWidget);
    expect(find.text('Status Anda:'), findsOneWidget);
    expect(find.text('Ubah Status'), findsOneWidget);

    // Verify local meeting point card & family section
    expect(
      find.text('Pilihan titik temu lokal (bukan shelter resmi)'),
      findsOneWidget,
    );
    expect(find.text('Keluarga'), findsWidgets);
    expect(find.text('Muat ulang status'), findsOneWidget);
    expect(find.text('Beranda'), findsOneWidget);
  });

  testWidgets(
    'PetaScreen / RiskMapScreen loads with interactive map, search, filter chips, and navigation card',
    (WidgetTester tester) async {
      await tester.pumpWidget(const MaterialApp(home: RiskMapScreen()));
      await tester.pump(const Duration(milliseconds: 100));

      // 1. ATURAN GLOBAL: Fixed Header & Fixed Bottom Navigation Bar
      expect(find.text('Peta Siaga & Evakuasi'), findsOneWidget);
      expect(find.text('Padang, Sumbar · GPS Siaga Aktif'), findsOneWidget);
      expect(find.text('Beranda'), findsOneWidget);
      expect(find.text('Peringatan'), findsOneWidget);
      expect(find.text('Peta Siaga'), findsOneWidget);
      expect(find.text('Keluarga'), findsOneWidget);

      // 2. SEARCH BAR & FILTER LOKASI (Di Atas Peta)
      expect(find.text('Cari shelter, RS, atau lokasi...'), findsOneWidget);
      expect(find.text('🏃 Shelter Terdekat'), findsOneWidget);
      expect(find.text('🏥 Rumah Sakit & PMI'), findsOneWidget);
      expect(find.text('⛺ Posko Darurat'), findsNothing);
      expect(find.text('🌊 Zona Tsunami'), findsOneWidget);

      // 3. KARTU NAVIGASI DARURAT (Di Bawah Peta)
      expect(find.text('Gedung TES UNP'), findsWidgets);
      expect(find.text('400 meter'), findsOneWidget);
      expect(find.text('5 mnt jalan kaki'), findsOneWidget);
      expect(find.text('Tampilkan Garis Bantu Arah'), findsOneWidget);

      // Atribusi penyedia tile wajib terlihat (OSM bila MAP_TILE_KEY kosong).
      expect(find.text('© OpenStreetMap contributors'), findsOneWidget);

      // 4. Uji Tap Filter Chip [🌊 Zona Tsunami]
      await tester.ensureVisible(find.text('🌊 Zona Tsunami'));
      await tester.tap(find.text('🌊 Zona Tsunami'));
      await tester.pump(const Duration(milliseconds: 100));

      // 5. Uji Tap Tombol "Mulai Rute Evakuasi (Jalan Kaki)"
      await tester.ensureVisible(find.text('Tampilkan Garis Bantu Arah'));
      await tester.tap(find.text('Tampilkan Garis Bantu Arah'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('PANDUAN GARIS BANTU ARAH (BUKAN RUTE AMAN)'), findsOneWidget);
    },
  );

  testWidgets(
    'PengaturanScreen / SettingsScreen loads preferences, checklist, and logout dialog',
    (WidgetTester tester) async {
      await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Pengaturan'), findsOneWidget);
      expect(find.text('Profil akun'), findsOneWidget);
      expect(find.text('Checklist Tas Siaga'), findsOneWidget);
      expect(find.text('Ubah kata sandi'), findsOneWidget);
      expect(find.text('Keluar akun'), findsOneWidget);
      expect(find.text('Hapus akun'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Kebijakan Privasi & Syarat Ketentuan'),
        200,
      );
      expect(find.text('Kebijakan Privasi & Syarat Ketentuan'), findsOneWidget);

      // Tanpa backend, preferensi menampilkan tombol coba lagi yang jujur
      expect(find.text('Preferensi gagal dimuat · Coba lagi'), findsOneWidget);

      // Uji Dialog Logout
      await tester.tap(find.text('Keluar akun'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Keluar akun?'), findsOneWidget);
      expect(find.text('Keluar'), findsOneWidget);
      expect(find.text('Batal'), findsOneWidget);
      await tester.tap(find.text('Batal'));
      await tester.pump(const Duration(milliseconds: 200));
    },
  );

  testWidgets(
    'PengaturanScreen menampilkan sheet Ubah kata sandi dan Hapus akun tervalidasi',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      var deleteCalls = 0;
      final mock = MockClient((request) async {
        if (request.url.path == '/api/me/' && request.method == 'DELETE') {
          deleteCalls += 1;
          return http.Response(
            jsonEncode({'status': 'success', 'message': 'Akun dihapus'}),
            200,
          );
        }
        return http.Response(
          jsonEncode({'status': 'error', 'message': 'Unavailable'}),
          400,
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(
            authService: AuthService(api: ApiClient.forTest(mock)),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      // 1. Sheet Ubah kata sandi memvalidasi minimal 8 karakter & konfirmasi.
      await tester.tap(find.text('Ubah kata sandi'));
      await tester.pumpAndSettle();
      expect(find.text('Kata sandi saat ini'), findsOneWidget);
      expect(find.text('SIMPAN KATA SANDI'), findsOneWidget);
      await tester.tap(find.text('SIMPAN KATA SANDI'));
      await tester.pump();
      expect(
        find.text('Kata sandi saat ini tidak boleh kosong'),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Tutup'));
      await tester.pumpAndSettle();

      // 2. Sheet Hapus akun menonaktifkan tombol saat password kosong.
      await tester.tap(find.text('Hapus akun'));
      await tester.pumpAndSettle();
      expect(find.text('Hapus akun permanen'), findsOneWidget);

      final btnFinder = find.widgetWithText(
        ElevatedButton,
        'Hapus Akun Permanen',
      );
      expect(tester.widget<ElevatedButton>(btnFinder).onPressed, isNull);

      await tester.enterText(
        find.widgetWithText(TextField, 'Masukkan kata sandi Anda'),
        'SandiBenar2026!',
      );
      await tester.pump();
      expect(tester.widget<ElevatedButton>(btnFinder).onPressed, isNotNull);

      await tester.tap(btnFinder);
      await tester.pumpAndSettle();
      expect(deleteCalls, 1);
      expect(find.text('Selamat Datang di SIGAP'), findsOneWidget);
    },
  );

  testWidgets(
    'PengaturanScreen membuka sheet Metode lokasi pilihan dan menyimpan perubahan',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      var currentMethod = 'ask';
      var patchMethod = '';
      final mock = MockClient((request) async {
        if (request.url.path == '/api/me/preferences/' &&
            request.method == 'GET') {
          return http.Response(
            jsonEncode({
              'status': 'success',
              'data': {
                'location_method': currentMethod,
                'alert_enabled': true,
                'news_enabled': true,
                'family_enabled': true,
              },
            }),
            200,
          );
        }
        if (request.url.path == '/api/me/preferences/' &&
            request.method == 'PATCH') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          patchMethod = body['location_method']?.toString() ?? '';
          currentMethod = patchMethod;
          return http.Response(
            jsonEncode({
              'status': 'success',
              'data': {
                'location_method': currentMethod,
                'alert_enabled': true,
                'news_enabled': true,
                'family_enabled': true,
              },
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({'status': 'error', 'message': 'Not found'}),
          404,
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(apiClient: ApiClient.forTest(mock)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Metode lokasi pilihan'), findsOneWidget);
      expect(find.text('Tanya setiap kali'), findsOneWidget);

      await tester.tap(find.text('Metode lokasi pilihan'));
      await tester.pumpAndSettle();

      // Sheet terbuka stabil dengan ketiga pilihan metode lokasi.
      expect(find.text('Lokasi perangkat'), findsOneWidget);
      expect(find.text('Pilih titik di peta'), findsOneWidget);

      await tester.tap(find.text('Lokasi perangkat'));
      await tester.pumpAndSettle();

      expect(patchMethod, 'gps');
      expect(find.text('Lokasi perangkat'), findsOneWidget);

      // Pilih "Pilih titik di peta" harus langsung membuka popup/layar peta.
      await tester.tap(find.text('Metode lokasi pilihan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pilih titik di peta'));
      await tester.pumpAndSettle();

      expect(find.text('Pilih lokasi'), findsOneWidget);
      expect(
        find.text('Ketuk peta untuk memasang atau memindahkan pin.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('Profile screen renders retry state when server unavailable', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: ProfileScreen()));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Profil gagal dimuat · Coba lagi'), findsOneWidget);
    expect(find.text('Dashboard'), findsOneWidget);
    expect(find.text('Peringatan'), findsOneWidget);
    expect(find.text('Peta risiko'), findsOneWidget);
    expect(find.text('Keluarga & Bantuan'), findsOneWidget);
  });

  testWidgets(
    'HomeScreen / DashboardScreen loads properly with dynamic state UI and quick actions',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      // Build demo: kontrol simulasi aktif sehingga alur darurat bisa diuji.
      await tester.pumpWidget(
        const MaterialApp(home: HomeScreen(showDemoControls: true)),
      );
      await tester.pump(const Duration(milliseconds: 200));

      // 1. Header
      expect(find.text('Halo, Warga Padang'), findsOneWidget);
      expect(find.text('Kota Padang, Sumbar'), findsOneWidget);
      expect(find.textContaining('09:41'), findsNothing);

      // 2. KARTU STATUS UTAMA - STATE AMAN (Default)
      expect(find.text('Prakiraan cuaca · BMKG'), findsOneWidget);

      // 2b. Banner Edukasi
      expect(
        find.text('Lokasi evakuasi & rumah sakit dapat dilihat di Peta Siaga.'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Tips Siaga: Pastikan powerbank Anda terisi penuh saat musim hujan.',
        ),
        findsOneWidget,
      );

      // 3. GRID 2x2 TINDAKAN CEPAT (Quick Actions)
      expect(find.text('Butuh bantuan: pilih grup'), findsOneWidget);
      expect(find.text('Laporkan aman ke grup'), findsOneWidget);
      expect(find.text('🔊 SIRINE SOS'), findsOneWidget);
      expect(find.text('📞 DARURAT 112'), findsOneWidget);

      // 4. BOTTOM NAVIGATION BAR (4 menu utama)
      expect(find.text('Beranda'), findsWidgets);
      expect(find.text('Peringatan'), findsWidgets);
      expect(find.text('Peta Siaga'), findsWidgets);
      expect(find.text('Keluarga'), findsWidgets);

      // 5. UJI STATE DARURAT (Dynamic State UI Switch)
      await tester.tap(find.text('Beranda').first);
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('PERINGATAN DARURAT AKTIF'), findsOneWidget);
      // Tanpa data server di tes, judul berasal dari penanda simulasi.
      expect(find.text('[SIMULASI] Gempa M 6.0 — Kota Padang'), findsOneWidget);
      expect(find.text('MODE SIMULASI — BUKAN PERINGATAN BMKG ASLI'), findsOneWidget);
      expect(find.text('🚨 BERPOTENSI TSUNAMI'), findsOneWidget);
      expect(find.text('🔊 Bacakan'), findsNothing);

      // Toggle penanda tsunami
      await tester.tap(find.text('🚨 BERPOTENSI TSUNAMI'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('✅ TIDAK BERPOTENSI TSUNAMI'), findsOneWidget);
    },
  );

  testWidgets(
    'Navigation routing, state preservation across tabs, and settings slide transition',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
      await tester.pump(const Duration(milliseconds: 200));

      // 1. Verifikasi tab awal adalah Beranda
      expect(find.text('Halo, Warga Padang'), findsOneWidget);
      expect(find.text('Prakiraan cuaca · BMKG'), findsOneWidget);

      // 2. Berpindah ke Tab Peringatan via Bottom Nav
      await tester.tap(find.text('Peringatan'));
      await tester.pump(const Duration(milliseconds: 300));

      // Header dan Bottom Bar tetap statis
      expect(find.text('Peringatan Bencana'), findsOneWidget);
      expect(find.text('Pusat Info & Peringatan Dini BMKG'), findsOneWidget);
      expect(find.text('🚨 Info Bencana'), findsOneWidget);
      expect(find.text('📖 Buku Saku'), findsOneWidget);

      // Switch ke sub-tab "📖 Buku Saku" di Peringatan
      await tester.tap(find.text('📖 Buku Saku'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Buku Saku Darurat'), findsOneWidget);
      Navigator.of(tester.element(find.text('Buku Saku Darurat'))).pop();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Panduan Saat Gempa'), findsOneWidget);

      // 3. Berpindah ke Tab Keluarga via Bottom Nav
      await tester.tap(find.text('Keluarga').last);
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Pantauan Keluarga'), findsOneWidget);
      expect(find.text('Status Anda:'), findsOneWidget);

      // 4. Kembali ke Tab Peringatan: Verifikasi STATE PRESERVATION
      await tester.tap(find.text('Peringatan'));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Panduan Saat Gempa'), findsOneWidget);

      // 5. Uji Navigasi Pengaturan (Settings Screen) via Slide-in
      final settingsIcon = find.byIcon(Icons.settings_outlined);
      expect(settingsIcon, findsOneWidget);
      await tester.tap(settingsIcon);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // Verifikasi PengaturanScreen terbuka
      expect(find.text('Pengaturan'), findsOneWidget);
      expect(find.text('Profil akun'), findsOneWidget);

      // Kembali dari Pengaturan
      Navigator.of(tester.element(find.text('Pengaturan'))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // Verifikasi kembali ke layar sebelumnya
      expect(find.text('Pengaturan'), findsNothing);
      expect(find.text('Peringatan Bencana'), findsOneWidget);
    },
  );

  testWidgets(
    'Prakiraan cuaca Beranda mengikuti titik wilayah tersimpan dan reload otomatis saat diubah',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({
        LocationPicker.locationMethodPrefsKey: 'manual',
        LocationPicker.manualLatPrefsKey: -0.78960,
        LocationPicker.manualLngPrefsKey: 100.39859,
      });

      final requestedWeatherUris = <Uri>[];
      final fakeApi = ApiClient.forTest(
        MockClient((req) async {
          if (req.url.path == '/api/weather/') {
            requestedWeatherUris.add(req.url);
            final lat = double.tryParse(req.url.queryParameters['lat'] ?? '') ?? 0;
            final isKotoTangah = lat > -0.85;
            return http.Response(
              jsonEncode({
                'status': 'success',
                'data': {
                  'area': isKotoTangah ? 'Balai Gadang' : 'Limau Manis',
                  'kecamatan': isKotoTangah ? 'Koto Tangah' : 'Pauh',
                  'adm4': isKotoTangah ? '13.71.11.1001' : '13.71.08.1001',
                  'time': '2026-12-17T01:00:00+07:00',
                  'temperature': isKotoTangah ? 24 : 25,
                  'description': isKotoTangah ? 'Berawan' : 'Hujan Ringan',
                  'humidity': 86,
                  'wind': 3,
                },
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('{}', 200);
        }),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            alertRepository: _UnavailableAlertRepository(),
            apiClient: fakeApi,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(requestedWeatherUris.length, 1);
      expect(requestedWeatherUris.first.queryParameters['lat'], '-0.78960');
      expect(requestedWeatherUris.first.queryParameters['lon'], '100.39859');
      expect(find.textContaining('Balai Gadang, Koto Tangah'), findsOneWidget);
      expect(find.text('24°C'), findsOneWidget);

      // Ubah titik wilayah manual -> kartu cuaca Beranda otomatis memuat ulang
      await LocationPicker.saveManualPoint(const LatLng(-0.88593, 100.50522));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(requestedWeatherUris.length, 2);
      expect(requestedWeatherUris.last.queryParameters['lat'], '-0.88593');
      expect(requestedWeatherUris.last.queryParameters['lon'], '100.50522');
      expect(find.textContaining('Limau Manis, Pauh'), findsOneWidget);
      expect(find.text('25°C'), findsOneWidget);
    },
  );

  testWidgets(
    'Header Beranda menampilkan foto profil tersimpan dan otomatis diperbarui saat profileVersion naik',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      TokenManager.overrideStoreForTesting(InMemoryKeyValueStore());
      addTearDown(() => TokenManager.overrideStoreForTesting(null));

      await TokenManager.saveUserData({
        'id': 'u-avatar',
        'full_name': 'Budi Santoso',
        'photo_url': 'https://cdn.sigap.test/avatars/budi-1.png',
      });

      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            alertRepository: _UnavailableAlertRepository(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Halo, Budi Santoso'), findsOneWidget);
      final imgBefore = tester.widget<Image>(find.byType(Image).first);
      expect(
        (imgBefore.image as NetworkImage).url,
        'https://cdn.sigap.test/avatars/budi-1.png',
      );

      await TokenManager.saveUserData({
        'id': 'u-avatar',
        'full_name': 'Budi Baru',
        'photo_url': 'https://cdn.sigap.test/avatars/budi-2.png',
      });
      AuthService.profileVersion.value++;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Halo, Budi Baru'), findsOneWidget);
      final imgAfter = tester.widget<Image>(find.byType(Image).first);
      expect(
        (imgAfter.image as NetworkImage).url,
        'https://cdn.sigap.test/avatars/budi-2.png',
      );
    },
  );
}
