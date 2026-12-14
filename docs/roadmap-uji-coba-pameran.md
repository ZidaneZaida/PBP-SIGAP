# Roadmap & Spesifikasi Handoff — SIGAP Menuju Versi Utama Siap Uji Coba & Pameran

Dokumen ini adalah panduan kerja tunggal (single source of truth) bagi agen atau pengembang berikutnya untuk menyelesaikan aplikasi **SIGAP (Siaga Bencana Kota Padang)** hingga mencapai **Versi Utama Siap Uji Coba Lapangan & Pameran (Exhibition / Trial Release Candidate)**, sekaligus memetakan langkah lanjutan menuju publikasi penuh di Google Play Store / Apple App Store.

**Tanggal pembuatan:** 2026-12-06  
**Baseline kode:** Pasca-penyelesaian Fase 0, Fase 1, dan Fase 2 (lihat §2).  
**Revisi 2026-12-06 (keputusan final pameran):** target 1 minggu, Android + Web, nama tetap `sigap`, otomasi gempa BMKG tanpa admin, Vision ditunda, push FCM naik ke P0. Lihat §3A.

---

## 0. Keputusan Final untuk Versi Uji Coba & Pameran (menggantikan §3)

| Topik | Keputusan |
|---|---|
| **Nama aplikasi** | Tetap `sigap` untuk pameran. Penggantian nama (dan Application ID) ditunda; Google Play menolak ID berawalan `com.example` dan ID tidak bisa diganti setelah rilis, jadi ID **wajib** diganti sebelum publikasi store. |
| **Platform** | **Android (fitur penuh, diutamakan)** + **Web di Vercel** (warga: fitur terbatas; petugas: tidak ada dashboard khusus). iOS dikeluarkan dari milestone ini. |
| **Pemicu gempa** | **Otomatis penuh dari BMKG**, tanpa input admin. `cron-job.org` (gratis, interval 1 menit, mendukung POST + header kustom) memanggil `POST /api/internal/sync-bmkg/`. Vercel Hobby tidak bisa dipakai (cron hanya 1x/hari, presisi ±59 menit). |
| **Ambang darurat** | Gempa BMKG `magnitude >= 5.0` memicu mode darurat + push; `expires_at` = 3 jam. Gempa kecil tetap dicatat untuk riwayat tanpa memicu mode darurat. |
| **Demo pameran** | `manage.py send_test_alert` — membuat alert berlabel **[LATIHAN]** dan mengirim lewat jalur push & mode darurat yang sama dengan gempa nyata. Tombol simulasi lokal hanya ada di build `ENABLE_DEMO_CONTROLS=true`. |
| **Django Admin** | Tidak dibuat dashboard petugas. Django Admin bawaan hanya untuk koreksi data darurat (mis. mengakhiri alert keliru). |
| **Tile peta** | **CARTO Basemaps** (wajib API key sejak 2026; gratis non-komersial ±5 juta tile/bulan). Key lewat `--dart-define=MAP_TILE_KEY` (URL Voyager tetap di `ApiConfig`). |
| **Push notification** | FCM Android = **P0** (inti fitur "gempa otomatis"). Push web ditunda; web cukup memanggil `/api/alerts/latest/` saat dibuka. |
| **SIGAP-Vision** | Tetap tampil dengan label simulasi, **dikerjakan paling akhir** setelah semua fitur lain siap dan dataset ML tersedia. |
| **Akun eksternal** | Firebase, Supabase (`avatars`), Brevo, CARTO, cron-job.org — panduan di `docs/setup-layanan-eksternal.md`. |

**Ditunda ke v1.1 (di luar 1 minggu):** Redis/Upstash (T6.2), throttle officer (T6.3), Sentry, CI GitHub Actions, backup otomatis, penggantian Application ID, model ML asli, push web.

**Artefak tambahan yang wajib:** `docs/setup-layanan-eksternal.md`, perbaikan `.gitignore` root (pola `android/` tanpa `/` sebelumnya ikut mengabaikan `app/android`), catatan bahwa `google-services.json` terikat ke Application ID sehingga harus dibuat ulang saat nama berganti.

---

## 1. Aturan Kerja Wajib bagi Agen Penerus

Setiap agen yang melanjutkan proyek ini **WAJIB** mematuhi aturan di `/home/yotsubyte/rules/rules-sigap.md`:

1. **Anti AI-Slop (`ai-slop` rubric):**
   - **Truthfulness (blocking):** Dilarang keras membuat tombol, dialog, atau alur palsu (mis. `Future.delayed` yang berpura-pura sukses, angka/metrik karangan, atau status "aman" saat server gagal). Jika fitur belum terhubung, sembunyikan atau beri label eksplisit yang jujur.
   - **Functional completeness:** Setiap interaksi wajib memiliki state *loading*, *disabled*, *empty*, dan *error* yang ramah pengguna (tanpa mencetak raw exception, URL internal, atau nama framework ke UI).
   - **Visual coherence & accessibility:** Konsisten dengan token `AppColors` (`app/lib/core/theme/app_colors.dart`), target sentuh minimal 44–48px, kontras teks memenuhi WCAG AA, dan hindari emoji dekoratif di pesan sistem/SnackBar.
2. **Clean code & best practice:** Pisahkan logika jaringan/bisnis di layer `data/` atau `services.py` (bukan di dalam widget/view). Semua service/repository harus *injectable* agar dapat diuji secara unit & widget test tanpa jaringan sungguhan.
3. **Komentar dokumentasi:** Setiap kelas, fungsi, dan metode baru atau yang diubah wajib memiliki komentar dokumentasi (`///` di Dart, docstring `"""..."""` di Python) yang menjelaskan **niat/tujuan** fungsinya.
4. **Tooltips & validasi:** Setiap `IconButton`, FAB ikon, tombol tutup modal, dan toggle visibilitas sandi wajib memiliki `tooltip`. Semua input pengguna wajib divalidasi di klien **dan** di server (*trust boundary*).
5. **QA gate per modul:** Jangan mencentang progres di `docs/implementation-progress.md` atau lanjut ke sprint berikutnya sebelum seluruh tes otomatis & linter lulus (lihat §8).
6. **Keamanan standar produksi:** Terapkan *least privilege*, pencegahan enumerasi akun, penyimpanan kredensial terenkripsi, rate-limiting pada endpoint sensitif, transaksi atomik untuk aksi destruktif, dan jangan pernah melakukan commit rahasia (`.env`, keystore `.jks`, service account JSON).
7. **Pecah menjadi tugas kecil:** Kerjakan satu ID tugas (`T3.1`, `T3.2`, dst.) sampai lulus QA, baru lanjut ke tugas berikutnya.

---

## 2. Kondisi Proyek Saat Ini (Baseline Terverifikasi)

### 2.1 Arsitektur Ringkas
- **Frontend (`app/`):** Flutter (Material 3, `compileSdk = 37` di Android, `flutter_map`, `sqflite`, `flutter_secure_storage`, `flutter_ble_peripheral`, `camera`, `image_picker`, `geolocator`, `audioplayers`, `torch_light`, `flutter_tts`). Base URL API dikonfigurasi lewat `--dart-define=API_BASE_URL=...` dengan default `https://pbp-sigap.vercel.app` (`app/lib/core/network/api_config.dart`).
- **Backend (`backend/`):** Django 5.2 + Django REST Framework + SimpleJWT (`ROTATE_REFRESH_TOKENS=True`, `BLACKLIST_AFTER_ROTATION=True`), dideploy serverless di Vercel (`backend/vercel.json`, `backend/api/index.py`) atau Render (`backend/Procfile`).
- **Database:** **Neon Serverless PostgreSQL** via `DATABASE_URL` (fallback lokal SQLite `db.sqlite3`).
- **Object Storage (Media Foto):** **Supabase Storage REST API** via `SUPABASE_URL` & `SUPABASE_SERVICE_KEY` (bucket `avatars` dan `damage-reports`). *Rekomendasi yang disepakati (revisi 2026-12-06):* tetap Supabase untuk uji coba/pameran — kode `upload_avatar`/`upload_damage_photo` sudah jadi dan teruji, dan filesystem Vercel read-only. **Catatan koreksi:** Neon kini punya *Neon Object Storage* (S3-compatible, 5 GB gratis/project, mendukung bucket `public_read`, region termasuk `aws-ap-southeast-1`). Migrasi ke Neon baru dipertimbangkan di v1.1; konsekuensinya menambah dependensi `boto3` dan menulis ulang dua fungsi unggah. Alternatif lain bila trafik foto membesar: Cloudflare R2.

### 2.2 Yang Sudah Selesai & Lulus QA (Jangan Diulang)
Seluruh pekerjaan Fase 0–2 berikut **sudah diimplementasikan** (catatan: pada saat dokumen ini dibuat, perubahan Fase 0–2 masih berada di *working tree* git dan belum di-commit — periksa `git status` sebelum memulai):

- **Baseline QA (Fase 0):** 5 widget test usang diperbarui; 6 peringatan lint dibersihkan.
- **Penghapusan fitur palsu & alur autentikasi nyata (Fase 1):**
  - Tombol/alur palsu "Masuk/Daftar dengan Google" dan `social_icons.dart` sudah dihapus.
  - Validator bersama di `app/lib/core/validation/validators.dart`. Input login sudah diselaraskan menjadi `Email`.
  - Lupa kata sandi terhubung penuh: FE `_ForgotPasswordSheet` → `POST /api/auth/password/reset/` → email berisi tautan `{PUBLIC_BASE_URL}/reset-password/?uid=...&token=...` → halaman web mandiri Django (`backend/apps/accounts/web_views.py` + `password_reset.html`) dengan CSRF, rate-limit `10/hour`, header `Cache-Control: no-store` & `Referrer-Policy: no-referrer`, serta pencabutan seluruh refresh token (`backend/apps/accounts/sessions.py`).
  - Unggah foto profil sungguhan di `profile_screen.dart` memakai `ImagePicker`, validasi JPEG/PNG ≤ 5 MB, `ApiClient.postMultipart`, `AuthService.uploadProfilePhoto`, indikator loading, dan tampilan `Image.network` ber-fallback inisial.
  - FAB palsu "Titik kumpul keluarga" di `peta_screen.dart` sudah dihapus; titik temu pribadi di `keluarga_screen.dart` tersimpan persisten di `SharedPreferences` (`sigap_local_family_meeting_point`) memakai katalog `PadangEvacuationData.allPoints` dengan keterangan jujur; pull-to-refresh Keluarga benar-benar memuat ulang data server & panel grup.
  - Pesan galat jaringan di `api_client.dart`, `login_screen.dart`, dan `register_screen.dart` sudah disanitasi.
- **Sesi JWT & siklus hidup akun standar produksi (Fase 2):**
  - Token access, refresh, dan data ringkas user dipindah ke `flutter_secure_storage` (`app/lib/core/storage/secure_kv_store.dart`, `token_manager.dart`) dengan migrasi otomatis satu kali dari `SharedPreferences`.
  - Auto-refresh JWT **single-flight** pada respons `401` di `api_client.dart` + rotasi token + 1x retry otomatis; gagal jaringan mempertahankan token lokal (offline-first); refresh ditolak (`400`/`401`) membersihkan kredensial dan memancarkan `SessionEvents.instance.onExpired` yang ditangani global di `main.dart` (redirect ke `LoginScreen`).
  - Fitur **Ubah kata sandi** (`POST /api/auth/password/change/`, throttle `5/hour`, mencabut semua sesi perangkat lain dan menerbitkan token baru untuk perangkat aktif) serta **Hapus akun** (`DELETE /api/me/`, throttle `5/hour`, wajib body `{"password": "..."}`, transaksi atomik, promosi admin penerus di grup multi-anggota atau hapus grup solo, anonimisasi akun, dan pembersihan data lokal FE) tersedia di `pengaturan_screen.dart` lewat `account_security_sheets.dart`.
- **Hasil QA terakhir yang tercatat:**
  - Backend: `ruff check .` bersih, `makemigrations --check --dry-run` tanpa perubahan, `manage.py test` → **87 tests OK**.
  - Frontend: `flutter analyze lib test` → `No issues found!`, `flutter test` → **101 passed, 1 skipped (BLE hardware), 0 failed**, `flutter build apk --debug` → **sukses**.

### 2.3 Klarifikasi Penting Agar Agen Lain Tidak Salah Arah
1. **Jangan hapus wrapper kompatibilitas:** `alerts_screen.dart` (`extends PeringatanScreen`), `risk_map_screen.dart` (`extends PetaScreen`), `family_assistance_screen.dart` (`typedef KeluargaScreen`), dan `settings_screen.dart` (`export 'pengaturan_screen.dart'`) adalah *compatibility wrapper* yang masih diimpor dari `profile_screen.dart` dan test — **bukan** kode duplikat yang harus dihapus tanpa migrasi impor.
2. **SIGAP-Vision (`MockDamageClassifier`):** User telah memutuskan membiarkan classifier simulasi beserta disclaimer yang sudah ada untuk tahap sekarang hingga dataset ML lokal tersedia (lihat §6). Jangan menyembunyikan layar SIGAP-Vision kecuali diminta user, tetapi pastikan disclaimer simulasi tetap jelas saat pameran.
3. **Quirk lingkungan lokal Linux di mesin ini:**
   - Virtualenv Python backend berada di `backend/server-django/bin/python` dan `backend/server-django/bin/ruff`.
   - Flutter SDK berada di `/home/yotsubyte/flutter/bin/flutter`.
   - `flutter analyze` pada lingkungan Linux ini bisa mengeluarkan error watcher inotify (`OS Error: Too many open files, errno = 24`) *setelah* selesai mencetak `No issues found!` — gunakan `flutter analyze lib test 2>&1 | tail -15` untuk membaca hasil diagnostik aktual.
   - `FlutterSecureKeyValueStore` di `app/lib/core/storage/secure_kv_store.dart` mendeteksi `Platform.environment.containsKey('FLUTTER_TEST')` dan beralih ke `InMemoryKeyValueStore` saat tes karena `flutter_secure_storage_linux` mencoba membuka soket D-Bus asli yang menggantung di dalam `FakeAsync`. **Jangan hapus deteksi ini.**

---

## 3. Keputusan Terbuka yang Wajib Dikonfirmasi ke User Sebelum Dieksekusi (`[NEEDS INPUT]`)

> **Status 2026-12-06:** kelima pertanyaan di bawah sudah dijawab oleh §0 (keputusan final pameran) dan tidak lagi memblokir pekerjaan: Q1 tetap `sigap` (ganti ID ditunda ke v1.1), Q2 CARTO Basemaps, Q3 Firebase/Supabase/Brevo dibutuhkan sesuai `docs/setup-layanan-eksternal.md`, Q4 kontrol simulasi dikontrol flag `ENABLE_DEMO_CONTROLS`, Q5 Android + Web saja. Tabel ini dipertahankan sebagai catatan historis.

Sebelum mengeksekusi tugas terkait, agen **WAJIB** meminta konfirmasi tertulis dari user untuk 5 item berikut (jangan menebak):

| ID | Pertanyaan / Keputusan | Dampak pada Tugas |
|---|---|---|
| **Q1** | **Nama final aplikasi & Application ID / Bundle ID** (saat ini masih `sigap` & `com.example.sigap`; user sebelumnya menyebut nama aplikasi masih mungkin berubah). | Memblokir **T3.1** dan **T5.1** (Firebase Android/iOS terikat ke Application ID). |
| **Q2** | **Penyedia tile peta pengganti OpenStreetMap publik** (MapTiler, Stadia Maps, Carto, atau server tile sendiri + API key jika ada). | Memblokir **T4.2** (`peta_screen.dart` & `location_picker.dart`). |
| **Q3** | **Ketersediaan kredensial layanan eksternal untuk pameran:** apakah sudah ada proyek Firebase (FCM), bucket Supabase (`avatars` & `damage-reports`), akun SMTP Brevo, dan instance Upstash Redis? | Mempengaruhi **T5.1**, **T6.2**, dan skenario uji manual pameran. |
| **Q4** | **Perilaku tombol Simulasi Darurat saat pameran:** apakah pill toggle darurat di `home_screen.dart` dan tombol `"Simulasikan Peringatan Darurat"` di `peringatan_screen.dart` ingin tetap tampil jelas untuk demo pameran (dengan label `"MODE SIMULASI PAMERAN"`), atau dikontrol lewat flag build `--dart-define=ENABLE_DEMO_CONTROLS=true`? | Mempengaruhi **T3.3**. |
| **Q5** | **Target platform pameran:** Android APK/AAB saja, atau termasuk iOS (TestFlight / perangkat iPhone fisik)? | Menentukan apakah konfigurasi signing/provisioning iOS dan `GoogleService-Info.plist` perlu dikerjakan di Sprint A & C. |

---

## 4. Prioritas Target: "Siap Uji Coba & Pameran" vs "Siap Publikasi Store"

Agar pengerjaan fokus dan tidak melebar:
- **Wajib untuk Uji Coba & Pameran (P0 — Prioritas Utama):** Sprint A (`T3.1`–`T3.4`), Sprint B (`T4.1`–`T4.3`), Sprint D inti (`T6.1`, `T6.2`, `T6.3`, `T6.4`), dan Sprint E (`QA-01`–`QA-04`).
- **Sangat Disarankan untuk Pameran & Wajib untuk Publikasi Store (P1):** Sprint C (`T5.1`–`T5.3` FCM push notification) dan Sprint D operasional (`T6.5` Sentry, backup SOP, CI).
- **Pasca-Pameran / Versi 1.1 (P2 — Di Luar Milestone Ini):** Lihat §6.

---

## 5. Rencana Pengerjaan Detail (Sprint A – Sprint E)

### Sprint A (Fase 3) — Identitas Aplikasi, Konfigurasi Build Rilis & UX Pameran

#### T3.1 Identitas Final, Label Aplikasi & Ikon Launcher *(butuh Q1)*
- **Target file:**
  - `app/android/app/build.gradle.kts` (`namespace`, `applicationId`)
  - `app/android/app/src/main/kotlin/.../MainActivity.kt` (pindahkan direktori paket sesuai `namespace` baru)
  - `app/android/app/src/main/AndroidManifest.xml` (`android:label` dari `"sigap"` menjadi nama resmi, mis. `"SIGAP Padang"`)
  - `app/ios/Runner/Info.plist` (`CFBundleDisplayName`, `CFBundleName`) & `app/ios/Runner.xcodeproj/project.pbxproj` (`PRODUCT_BUNDLE_IDENTIFIER`)
  - `app/pubspec.yaml` (`description` tidak lagi `"A new Flutter project."`, versi rilis `version: 1.0.0+1`)
  - Aset ikon launcher Android (`mipmap-*`) & iOS (`Assets.xcassets/AppIcon.appiconset`) yang dibangkitkan dari `app/assets/logo_sigap.png` (mis. menggunakan `flutter_launcher_icons` di `dev_dependencies`, bukan ikon bawaan Flutter).
- **Kriteria selesai:** Tidak ada lagi string `com.example.sigap` atau `"A new Flutter project."`; ikon aplikasi menampilkan logo SIGAP saat diinstal di perangkat.

#### T3.2 Signing Rilis Android, R8/ProGuard & Build APK/AAB Release — **SELESAI 2026-12-06**
- `app/android/app/build.gradle.kts`: `signingConfigs.release` dibaca dari `android/key.properties` bila ada; bila tidak, build rilis jatuh ke keystore **debug** dan mencetak peringatan (tidak boleh diunggah ke store). `buildTypes.release` menyalakan `isMinifyEnabled=true` + `isShrinkResources=true` + `proguardFiles(proguard-android-optimize.txt, proguard-rules.pro)`.
- `app/android/app/proguard-rules.pro` [NEW]: keep untuk flutter_secure_storage, sqflite, flutter_ble_peripheral, camera/androidx.camera, Firebase, permission_handler, geolocator, io.flutter; `-dontwarn` untuk Play Core deferred components (tidak dipakai) dan org.jetbrains.annotations.
- `docs/testing-online.md`: bagian baru "Build Rilis APK/AAB Pameran (signing + R8)" — perintah `keytool`, isi `key.properties`, `flutter build apk --release --obfuscate --split-debug-info`, dan catatan ganti Application ID sebelum store.
- **QA:** `flutter build apk --release` **sukses** (71.5 MB, R8 aktif). Dua kegagalan R8 ditemukan & diperbaiki lewat iterasi: (1) `import` di `.kts` harus paling atas sebelum `plugins`; (2) missing class Play Core → `-dontwarn`. `flutter analyze` bersih.

Catatan: **T3.1 (ganti Application ID/ikon) tetap ditunda** sesuai §0 (nama belum final; Play menolak `com.example.sigap`, ID tak bisa diganti setelah rilis). Ikon launcher & ID dikerjakan saat nama final ditetapkan.


#### T3.3 Pengelolaan Mode Simulasi Darurat yang Jujur untuk Pameran — **SELESAI 2026-12-06**
- `app/lib/core/config/app_flags.dart` [NEW]: `AppFlags.enableDemoControls = bool.fromEnvironment('ENABLE_DEMO_CONTROLS')` (default `false`) + `AppFlags.simulationBannerText`.
- `HomeScreen` & `PeringatanScreen` (dan `AlertsScreen`) menerima `showDemoControls` (default flag) agar build produksi tidak punya pemicu peringatan palsu.
  - Flag mati: pill header jadi indikator status saja (`Tooltip`), badge tsunami tidak bisa dibalik, switcher & tombol "Simulasikan Peringatan Darurat" disembunyikan.
  - Flag nyala: label `Mode: Simulasi`, `Tooltip` pada setiap kontrol, dan pita **MODE SIMULASI — BUKAN PERINGATAN BMKG ASLI** (`Semantics` + teks) tampil selama darurat berasal dari simulasi lokal.
- **Truthfulness (bug diperbaiki):** kartu darurat dulu selalu menampilkan "Gempa Bumi M 6.0", "Jarak dari lokasi Anda: 14 km", dan episentrum statis walau peringatan berasal dari BMKG. Kini judul/wilayah/kedalaman diambil dari `AlertItem` server (`_emergencyHeadline`, `_emergencyVicinityLine`); "Bacakan" juga memakai data server. Simulasi berlabel `[SIMULASI]`.
- `SplashScreen`: teks simulasi tidak lagi berbunyi "PERINGATAN DARURAT RESMI BMKG", dan keputusan darurat memakai `AlertRepository.fetchStatus()` (backend yang menentukan ambang & masa berlaku) alih-alih `magnitude >= 5.0` mentah.
- `HomeScreen.alertRepository` ditambahkan (injectable) agar kartu darurat bisa diuji tanpa jaringan.
- **Test:** `fe06_emergency_state_test.dart` bertambah 6 tes (flag default mati, pill nonaktif, badge tsunami nonaktif, tombol simulasi tersembunyi/tersedia, kartu darurat dari data server) → **114 lulus / 1 dilewati**. `widget_test.dart` disesuaikan (`showDemoControls: true`). `flutter analyze` bersih; `flutter build apk --debug --dart-define=ENABLE_DEMO_CONTROLS=true` berhasil; `manage.py test` 97 OK.

#### T3.3x Perbaikan FCM (prasyarat, selesai 2026-12-06)
- `_initialized` dijadikan statis: sebelumnya tiap `PushNotificationService()` baru memasang ulang `onRegistered`/`onMessageOpenedApp`, menyebabkan token terkirim dobel dan navigasi tap terjadi dua kali. Panggilan ulang kini hanya mendaftarkan token (menutup kasus login-ulang setelah logout).
- `init()` dipanggil tanpa cek login di `_SigapAppState.initState` → tamu diminta izin notifikasi. Pemanggilan dihapus; `init()` hanya dari `main()` (sesi login) dan layar Login/Register.
- `getInitialMessage()` dipindah ke `PushNotificationService.takeInitialMessage()` dan dipakai `SplashScreen._finishAndNavigate`, agar notifikasi cold-start tidak hilang tertimpa navigasi Splash.
- Getter `lastKnownToken` dihapus (tidak dipakai).

#### T3.4 Penjelasan Izin (Permission Rationale) & Kelengkapan Aksesibilitas UI — **SELESAI 2026-12-06**
- `app/lib/widgets/permission_rationale.dart` [NEW]: `showPermissionRationale(context, icon:, title:, reason:, dataNote:)` — dialog Material berbahasa Indonesia yang menjelaskan **mengapa** izin dibutuhkan dan **data apa yang tidak dikirim**, dengan tombol `Izinkan` / `Nanti saja`.
- Dipasang sebelum dialog izin sistem pada tiga titik:
  - `evacuation_guide_screen.dart` (lokasi) — hanya pada pemanggilan yang dipicu pengguna (`showFeedback == true`), tidak saat layar dibuka otomatis.
  - `damage_camera_screen.dart` (kamera Vision) — menegaskan foto tidak dikirim diam-diam; menolak tetap boleh memakai galeri.
  - `emergency_beacon_screen.dart` (Bluetooth Suar SOS) — menegaskan suar 100% on-device.
- `location_picker.dart` diperiksa: hanya pemilih titik di peta, tidak meminta izin, jadi tidak perlu rationale.
- **Tooltip audit:** 10 `IconButton` tanpa `tooltip` diberi label pada `home_screen.dart` (pengaturan), `peringatan_screen.dart` (pengaturan, tutup panduan), `peta_screen.dart` (filter, pengaturan, hapus pencarian, perbesar, perkecil, tutup), dan `keluarga_screen.dart` (tutup). Audit skrip: 0 sisa.
- **Test:** `test/permission_rationale_test.dart` [NEW] 3 tes (isi dialog, `Izinkan` → true, `Nanti saja` → false). `fe09_emergency_beacon_screen_test.dart` diberi helper `tapAllowBle`. `fe07_evacuation_guide_test.dart` tetap lulus (rationale di-skip pada pemanggilan otomatis).
- **QA:** `flutter analyze` bersih; `flutter test` **117 lulus / 1 dilewati**; `flutter build apk --debug` sukses; `manage.py test` 97 OK (dijalankan 3x, satu run awal gagal acak karena race pada data seed lalu lulus konsisten).

---

### Sprint B (Fase 4) — Kepatuhan Legal, Privasi & Tile Peta Produksi

#### T4.1 Halaman Kebijakan Privasi, Syarat & Ketentuan, serta Panduan Hapus Akun
- **Target file (Backend):**
  - `backend/apps/common/web_views.py` [NEW] & template HTML mandiri di `backend/apps/common/templates/common/` (`privacy_policy.html`, `terms.html`, `account_deletion.html`) dengan gaya seragam seperti `password_reset.html` (ringan, tanpa CDN eksternal, responsif, Bahasa Indonesia).
  - `backend/config/urls.py`: daftarkan `/privacy/`, `/terms/`, dan `/account-deletion/`.
  - `backend/apps/common/tests/test_legal_pages.py` [NEW]: pastikan ketiga URL mengembalikan HTTP `200` dan memuat informasi jenis data yang dikumpulkan (akun, lokasi opsional, foto laporan, tidak ada pengiriman data pada Suar SOS BLE) serta tata cara hapus akun.
- **Target file (Frontend):**
  - `app/lib/features/auth/presentation/screens/register_screen.dart`: ubah teks checkbox persetujuan (sekitar baris 488) menjadi `Text.rich` dengan tautan yang dapat diketuk untuk membuka ringkasan/modal atau halaman web Kebijakan Privasi & Syarat Ketentuan.
  - `app/lib/features/settings/presentation/screens/pengaturan_screen.dart`: tambahkan menu `"Kebijakan Privasi & Syarat Ketentuan"` serta informasi versi aplikasi & disclaimer sumber data.
- **Kriteria selesai:** Checkbox di halaman registrasi tidak lagi merujuk dokumen fiktif; URL publik `/privacy/` dan `/account-deletion/` siap dipakai di Google Play Console & pameran.

**Status: SELESAI 2026-12-07 (kode).** Sisa manual: isi `LEGAL_CONTACT_EMAIL` (`docs/setup-layanan-eksternal.md` §8). Sebelum diisi, halaman menampilkan `[EMAIL KONTAK]`.
- Backend: `apps/common/web_views.py` (`LegalPageView`), template `common/legal_base.html` + `privacy_policy.html`, `terms.html`, `account_deletion.html`; route di `config/urls.py`; env `LEGAL_CONTACT_NAME`, `LEGAL_CONTACT_EMAIL`, `LEGAL_EFFECTIVE_DATE` di `settings.py` dan `.env.example`.
- Isi halaman mengikuti kode: hapus akun menganonimkan akun; laporan kerusakan, riwayat status keselamatan, dan file foto di storage tetap tersimpan tanpa identitas, bisa diminta hapus lewat email.
- Frontend: dependensi baru `url_launcher`; `widgets/legal_links.dart` (tautan di registrasi + `openLegalPage`); menu "Kebijakan Privasi & Syarat Ketentuan", versi `SIGAP 1.0.0` (statis), dan disclaimer BMKG di Pengaturan; `<queries>` VIEW https di `AndroidManifest.xml`.
- Tes: `apps/common/tests/test_legal_pages.py` (3 tes); `widget_test.dart` memastikan tautan tampil. Backend 100 tes OK, `check --deploy` 0 issue, `flutter test` 117 lulus.

#### T4.2 Migrasi Tile Peta Produksi & Verifikasi Atribusi *(butuh Q2)*
- **Masalah saat ini:** `app/lib/features/map/presentation/screens/peta_screen.dart` (baris 669) dan `app/lib/widgets/location_picker.dart` (baris 117) masih memakai `https://tile.openstreetmap.org/{z}/{x}/{y}.png` secara langsung. Selain melanggar OSM Tile Usage Policy untuk aplikasi produksi, `peta_screen.dart` belum menampilkan `SimpleAttributionWidget` (baru ada di `location_picker.dart`).
- **Target file:**
  - `app/lib/core/network/api_config.dart`: tambahkan `mapTileUrl` (`String.fromEnvironment('MAP_TILE_URL', defaultValue: ...)`) dan `mapAttributionLabel`, serta selaraskan `userAgentPackageName` dengan Application ID final dari T3.1.
  - `app/lib/features/map/presentation/screens/peta_screen.dart` & `app/lib/widgets/location_picker.dart`: konsumsi `ApiConfig.mapTileUrl` dan pastikan keduanya menampilkan `RichAttributionWidget` / `SimpleAttributionWidget` (`© OpenStreetMap contributors` + nama penyedia tile) yang terlihat jelas dan tidak tertutup kontrol lain.
- **Kriteria selesai:** Tile URL dapat diganti saat build tanpa mengubah kode; atribusi tampil di kedua peta; tidak ada warning kebijakan OSM saat memakai penyedia tile produksi.

**Status: SELESAI 2026-12-07 (kode).** Sisa manual: minta key CARTO (`docs/setup-layanan-eksternal.md` §2).
- `app/lib/core/network/api_config.dart`: `mapTileKey` (`--dart-define=MAP_TILE_KEY`), `mapTileUrl` (CARTO Voyager `rastertiles/voyager/{z}/{x}/{y}.png?key=`; fallback OSM publik bila key kosong agar dev & `flutter test` jalan), `mapAttribution`, `mapUserAgentPackage`.
- `peta_screen.dart` & `location_picker.dart`: memakai `ApiConfig`. Atribusi `peta_screen` ditaruh kiri sejajar tombol kontrol (`bottom: 230`) karena kartu navigasi bawah menutupi pojok bawah.
- `MAP_TILE_URL` sengaja tidak dibuat (YAGNI); tambah bila pindah penyedia. `userAgentPackageName` diselaraskan saat T3.1.
- Tes: `widget_test.dart` memastikan atribusi tampil.
- `docs/setup-layanan-eksternal.md` [NEW]: checklist & panduan CARTO, Firebase, Supabase, Brevo, cron-job.org, keystore, T3.1.

#### T4.3 Audit Klaim & Disclaimer Sumber Data
- **Target file:** `app/lib/features/alerts/presentation/screens/peringatan_screen.dart`, `app/lib/features/dashboard/presentation/screens/home_screen.dart`, `app/lib/features/map/presentation/screens/peta_screen.dart`, `app/lib/features/evacuation/presentation/screens/evacuation_guide_screen.dart`.
- **Perubahan:** Pastikan seluruh data BMKG mencantumkan sumber `"Sumber: BMKG (data.bmkg.go.id)"` dan waktu pembaruan terakhir; titik posko/shelter yang berstatus `unverified` di backend tidak ditampilkan seolah-olah sudah diverifikasi resmi BPBD; dan kartu SIGAP-Vision tetap mempertahankan label simulasi dengan jelas.

---

### Sprint C (Fase 5) — Push Notification Peringatan Bencana (FCM End-to-End) *(butuh Q1 & Q3)*

Backend sudah siap di `backend/apps/notifications/fcm.py` dan endpoint `POST/DELETE /api/me/device-token/`. Yang belum ada seluruhnya berada di sisi Flutter:

#### T5.1 Konfigurasi Firebase Client (Android & iOS)
- Tambahkan dependency `firebase_core`, `firebase_messaging`, dan `flutter_local_notifications` di `app/pubspec.yaml`.
- Pasang `app/android/app/google-services.json` (dan `GoogleService-Info.plist` bila iOS masuk cakupan Q5) + plugin Google Services di `android/settings.gradle.kts` & `android/app/build.gradle.kts`.
- Pastikan aplikasi tetap bisa dijalankan dengan aman (graceful fallback) pada `flutter test` maupun build lokal tanpa file Firebase aktif.

#### T5.2 Registrasi & Pencabutan Token Perangkat Otomatis
- **Target file:**
  - `app/lib/core/network/api_config.dart`: tambahkan `static const String deviceToken = '/api/me/device-token/';`.
  - `app/lib/core/services/push_notification_service.dart` [NEW]:
    - Meminta izin notifikasi (`POST_NOTIFICATIONS` di Android 13+ / izin iOS) dengan penjelasan konteks peringatan bencana.
    - Mengambil FCM token, mengirim `POST /api/me/device-token/` (`{"fcm_token": ..., "platform": "android"|"ios"}`) setelah login/register dan saat startup bila sudah login, serta mendengarkan `onTokenRefresh`.
    - Pada `AuthService.logout()` dan `AuthService.deleteAccount()`, panggil `DELETE /api/me/device-token/` sebelum menghapus kredensial lokal.
  - Tambahkan unit test menggunakan fake messaging client + `ApiClient.forTest`.

#### T5.3 Penanganan Notifikasi Foreground, Background & Terminated
- Buat Android Notification Channel prioritas tertinggi (`sigap_emergency_alerts`, `Importance.max`, suara & getar aktif) untuk peringatan gempa/tsunami, serta channel terpisah untuk pembaruan status keluarga (`sigap_family_updates`).
- Tangani pesan masuk saat foreground (tampilkan notifikasi lokal), background (`@pragma('vm:entry-point')` top-level handler), dan saat notifikasi diketuk dari kondisi terminated/background (navigasi langsung ke tab Peringatan / layar Evakuasi atau tab Keluarga sesuai `data['type']`).
- Uji end-to-end dengan mengirim alert dari endpoint `POST /api/officer/alerts/` (atau Django Admin) dan memverifikasi notifikasi masuk di HP fisik saat aplikasi ditutup.

#### Status T5 setelah 2026-12-06 (yang sudah dikerjakan)

- `firebase_core ^5.2.0`, `firebase_messaging ^17.1.0` ditambahkan ke `app/pubspec.yaml`.
- `app/lib/core/services/push_notification_service.dart` [NEW]: `init()` meminta izin, mendengarkan `onRegistered` untuk rotasi token, dan `registerCurrentToken()` mengirim `POST /api/me/device-token/`. Semua kegagalan ditelan `debugPrint` sehingga build tanpa Firebase tetap jalan.
- `app/lib/main.dart`: `PushNotificationService().init()` dipanggil bila sudah login.
- `app/lib/features/auth/data/auth_service.dart`: `logout()` memanggil `unregisterCurrentToken()` (DELETE + `FirebaseMessaging.unregister()`).
- `app/android/app/build.gradle.kts` + `settings.gradle.kts`: plugin Google Services `4.4.4` didaftarkan, diterapkan hanya bila `google-services.json` ada. `google-services.json` masuk `.gitignore`.
- `app/android/app/src/main/AndroidManifest.xml`: izin `POST_NOTIFICATIONS` dan `default_notification_channel_id = sigap_alert`.
- `backend/apps/notifications/fcm.py`: `AndroidConfig(priority="high", notification=AndroidNotification(channel_id="sigap_alert", default_sound, default_vibrate_timings))`. **Nama channel harus tetap `sigap_alert`** — samakan dengan manifest.
- `app/lib/features/alerts/data/alert_repository.dart`: `AlertStatus` + `fetchStatus()` membaca `is_emergency` dari `GET /api/alerts/latest/`.
- `app/lib/features/dashboard/presentation/screens/home_screen.dart`: `_isEmergency` kini diisi dari `fetchStatus()` tiap 60 detik, bukan dari `initialEmergencyState`. Parameter itu tetap ada sebagai status awal untuk demo/uji.
- **Belum dikerjakan (butuh `google-services.json` + HP fisik):** `flutter_local_notifications` untuk notifikasi saat foreground, channel `sigap_family_updates`, dan uji kirim nyata. `onNotificationTap` sudah disediakan tetapi belum dipakai untuk navigasi.

---

#### T5.4 Buat Channel `sigap_alert` di sisi Android — **SELESAI 2026-12-06 (Hari 3)**
- `firebase_messaging` tidak membuat channel otomatis; pesan latar belakang dengan `channel_id` yang belum ada akan memakai channel default dan kehilangan suara/getar.
- `app/android/app/src/main/kotlin/com/example/sigap/MainActivity.kt`: `onCreate` memanggil `ensureEmergencyChannel()` yang membuat `NotificationChannel("sigap_alert", "Peringatan Darurat SIGAP", IMPORTANCE_HIGH)` dengan bunyi bawaan, getar, dan `VISIBILITY_PUBLIC`. Aman dipanggil berulang.
- Nama `sigap_alert` dipakai seragam di tiga tempat: `CHANNEL_ID` (Kotlin), `default_notification_channel_id` (manifest), dan `AndroidNotification(channel_id=...)` (`backend/apps/notifications/fcm.py`). Tes `test_fcm.py` mengunci nilai backend.

#### T5.5 Sisa FCM yang sudah ditutup (Hari 3)
- `PushNotificationService.init()` kini juga dipanggil dari `login_screen.dart` dan `register_screen.dart` setelah autentikasi sukses, sehingga pengguna yang baru masuk di sesi berjalan ikut terdaftar (sebelumnya hanya `main()` untuk sesi yang sudah ada).
- Token FCM terakhir disimpan di `PushNotificationService._lastToken`; `unregisterCurrentToken()` memakainya lebih dulu agar keluar tidak menunggu stream `onRegistered` 5 detik lalu melewati `DELETE`.
- `HomeScreen.initialTab` (0–3, dijepit) + `DashboardScreen` meneruskan parameter itu. `main.dart` memasang `PushNotificationService.onNotificationTap` yang membuka Beranda di tab Peringatan saat notifikasi diketuk.
- Perbaikan bug ditemukan saat QA: `AlertRepository.fetchStatus()` membaca `response['data']` padahal `ApiClient` sudah membuka amplopnya — akibatnya `is_emergency` selalu `false`. Juga `_fetch()` (daftar peringatan) dan `_weather` (Beranda) kini menangkap galat jaringan sehingga layar tidak melempar exception ke UI.


### Sprint D (Fase 6) — Hardening Operasional Backend & Data Pameran

#### T6.1 Pengerasan Konfigurasi Produksi (`check --deploy` 0 Warning)
- **Target file:** `backend/config/settings.py`, `backend/.env.example`.
- **Perubahan:**
  - Saat `not DEBUG and "test" not in sys.argv`: gagalkan startup dengan `ImproperlyConfigured` jika `SECRET_KEY` kosong, panjang `< 50`, atau masih bernilai `"dev-insecure-key"`.
  - Jadikan `SECURE_HSTS_SECONDS = env.int("SECURE_HSTS_SECONDS", default=31536000)` (dapat di-override `0` via env bila butuh rollback, default aman di produksi), beserta `SECURE_HSTS_INCLUDE_SUBDOMAINS = env.bool(...)` dan `SECURE_HSTS_PRELOAD = env.bool(...)`.
  - Verifikasi `DEBUG=False SECRET_KEY=<50+ char acak> DATABASE_URL= python manage.py check --deploy` menghasilkan **0 issues**.

#### T6.2 Cache & Rate-Limit Terdistribusi (Redis / Upstash) *(butuh Q3)*
- **Masalah saat ini:** `backend/config/settings.py` menggunakan `LocMemCache`. Pada deployment serverless (Vercel), setiap cold-start/instance punya memori sendiri sehingga rate-limit (`login`, `password_reset`, `damage_report`, `account_delete`) dan cache BMKG tidak konsisten lintas instance.
- **Target file:** `backend/requirements.txt` (`django-redis` atau backend Redis bawaan Django 5.2 `django.core.cache.backends.redis.RedisCache` + `redis`), `backend/config/settings.py`, `backend/.env.example`.
- **Perubahan:** Jika `REDIS_URL` diisi, gunakan `django.core.cache.backends.redis.RedisCache` (mendukung `rediss://` TLS untuk Upstash); jika kosong (development/test lokal), fallback aman ke `LocMemCache`.

#### T6.3 Throttle Khusus Endpoint Petugas (`officer/*`)
- **Target file:** `backend/config/settings.py`, `backend/apps/alerts/views.py`, `backend/apps/map/views.py`, `backend/apps/damage_assessment/views.py`.
- **Perubahan:** Tambahkan scope throttle `"officer": "120/min"` (atau sesuai kebutuhan) menggunakan `FlexibleScopedRateThrottle` pada seluruh view ber-permission `IsOfficer` (`OfficerAlertListCreateView`, `OfficerAlertDetailView`, `OfficerDamageReportPendingView`, `OfficerDamageReportVerifyView`, dan endpoint officer di `apps/map/views.py`), sehingga tidak bercampur dengan throttle anonim. Centang item keamanan terkait di `docs/implementation-progress.md` setelah dites.

#### T6.4 Kesiapan Data Pameran & Sinkronisasi BMKG
- **Target file:** `backend/apps/common/management/commands/seed_demo.py`, `backend/apps/map/`, `backend/apps/alerts/`.
- **Perubahan:**
  - Tinjau `seed_demo.py`: pastikan data posko/shelter Kota Padang, panduan evakuasi, berita contoh, dan kontak darurat lengkap untuk pameran, namun **pisahkan** flag pembuatan akun demo (`--with-demo-users`) agar kredensial demo (`Password123!`) tidak pernah terbuat tidak sengaja di database produksi.
  - **(BE-03)** Tambahkan fixture/seed polygon zona aman DEMNAS (`safe_zones.json`) atau verifikasi data `RiskZone` di database produksi agar `GET /api/map/risk-zones/` tidak kosong.
  - **(BE-02)** Karena Vercel serverless tidak menjalankan scheduler in-process, sediakan endpoint internal terproteksi `INTERNAL_SYNC_TOKEN` (cek apakah sudah ada di `apps/common` / `apps/alerts`) dan dokumentasikan setup Vercel Cron / GitHub Actions cron setiap 2–5 menit untuk menyegarkan data BMKG + memicu FCM otomatis bila ada gempa signifikan baru.

#### T6.5 Observabilitas, Backup & CI Otomatis
- **Observabilitas:** Tambahkan integrasi `sentry-sdk[django]` opsional (aktif hanya bila `SENTRY_DSN` terisi di env) di backend dan `sentry_flutter` (opsional via `--dart-define=SENTRY_DSN=...`) di frontend.
- **Backup DB:** Dokumentasikan perintah `pg_dump` rutin dan prosedur restore untuk Neon Postgres di `docs/testing-online.md` (atau `docs/engineering/operations.md`).
- **CI (`.github/workflows/ci.yml` [NEW]):** Jalankan otomatis pada setiap push/PR:
  1. Backend: `ruff check .`, `manage.py makemigrations --check --dry-run`, `manage.py test`.
  2. Frontend: `flutter analyze`, `flutter test`.

---

### Sprint E — QA Perangkat Fisik & Daftar Cek Siap Pameran (Go / No-Go)

Sebelum hari uji coba atau pameran, jalankan seluruh skenario berikut di **minimal 1 perangkat Android fisik** (dan 1 perangkat kedua untuk pengujian keluarga/sesi):

1. **QA-01 (Emergency Beacon BLE Offline):** Aktifkan Mode Pesawat + nyalakan Bluetooth → buka Suar SOS Darurat → uji iklan BLE (verifikasi terbaca aplikasi scanner seperti nRF Connect dengan UUID kustom SIGAP), sirene audio, dan strobo Morse SOS → uji konfirmasi "Hentikan semua suar".
2. **QA-02 (SIGAP-Vision Offline → Online → Heatmap):** Ambil foto di mode pesawat → pastikan laporan tersimpan lokal (`pendingSync`) → nyalakan internet → pastikan auto-sync mengirim 1x tanpa duplikasi (`client_report_id`) → petugas memverifikasi via endpoint `officer/damage-reports/{id}/verify/` → pastikan muncul di layer heatmap `PetaScreen`.
3. **QA-03 (Autentikasi & Siklus Hidup Sesi):**
   - Daftar akun baru → unggah foto profil (kamera & galeri) → restart app → foto tetap tampil.
   - Uji lupa kata sandi → klik tautan di email → ubah sandi di `/reset-password/` → pastikan sesi lama otomatis keluar dan login sandi baru berhasil.
   - Uji auto-refresh dengan `ACCESS_TOKEN_LIFETIME_MINUTES=1` di staging → tunggu > 1 menit → buka Profil/Keluarga → tetap mulus tanpa 401.
   - Uji ubah kata sandi di HP A → pastikan HP B diarahkan ke Login pada request berikutnya.
   - Uji hapus akun dengan akun percobaan → pastikan tidak bisa login ulang dan grup keluarga tetap sehat.
4. **QA-04 (Push Notification & Mode Darurat Pameran):** Kirim peringatan uji dari akun petugas → pastikan notifikasi masuk saat aplikasi tertutup → ketuk notifikasi membuka informasi peringatan. Uji pula alur Mode Darurat & Panduan Evakuasi saat koneksi Wi-Fi lambat/putus.
5. **QA-05 (Checklist Aset Pameran):**
   - 2 akun siap pakai untuk demo (`warga` dan `petugas`, dengan kata sandi kuat khusus pameran — bukan `Password123!`).
   - APK rilis sudah terpasang di perangkat demo dan diuji login terhadap server produksi (`https://pbp-sigap.vercel.app`).
   - Pastikan seluruh env produksi pada §7 sudah terisi di dashboard Vercel.

---

## 6. Di Luar Cakupan Versi Uji Coba / Pameran (Backlog v1.1)

Item berikut **sengaja ditunda** agar tidak menghambat jadwal uji coba/pameran:
- **Model ML TFLite asli SIGAP-Vision (Fase E):** Membutuhkan pengumpulan dataset (SDNET2018 + foto bangunan lokal Padang), fine-tuning EfficientNet-Lite0 (`model_v1.tflite` < 8 MB), dan implementasi `TfliteDamageClassifier implements DamageClassifier`. Arsitektur injeksi satu titik sudah siap.
- **Google Sign-In OAuth sungguhan:** Membutuhkan konfigurasi OAuth consent screen + endpoint verifikasi ID Token Google di backend.
- **Background Service BLE saat layar terkunci (NFR-BLE-02):** Membutuhkan Android Foreground Service khusus (`FOREGROUND_SERVICE_CONNECTED_DEVICE`) beserta deklarasi Play Console.
- **Penyatuan nama layar legacy:** Menghapus wrapper `AlertsScreen`/`RiskMapScreen`/`FamilyAssistanceScreen`/`SettingsScreen` setelah seluruh impor lama dibersihkan.

---

## 7. Daftar Environment Variables Produksi Backend

Pastikan variabel berikut terkonfigurasi di Vercel/Render sebelum uji coba & pameran:

| Variabel | Wajib (Pameran) | Keterangan |
|---|---|---|
| `SECRET_KEY` | Ya | String acak ≥ 50 karakter (bukan nilai default). |
| `DEBUG` | Ya | `False`. |
| `ALLOWED_HOSTS` | Ya | Domain produksi (mis. `.vercel.app` atau domain kustom). |
| `DATABASE_URL` | Ya | Connection string Neon Postgres (`?sslmode=require`). |
| `REQUIRE_DATABASE_URL` | Ya | `True` (gagal cepat bila DB lupa diset di filesystem read-only). |
| `PUBLIC_BASE_URL` | Ya | URL publik backend (mis. `https://pbp-sigap.vercel.app`) untuk tautan `/reset-password/`. |
| `CORS_ALLOWED_ORIGINS` | Ya | Origin web/admin yang diizinkan. |
| `CSRF_TRUSTED_ORIGINS` | Ya | `https://pbp-sigap.vercel.app` (wajib agar form POST `/reset-password/` lolos CSRF di HTTPS). |
| `EMAIL_HOST`, `EMAIL_PORT`, `EMAIL_HOST_USER`, `EMAIL_HOST_PASSWORD`, `DEFAULT_FROM_EMAIL` | Ya (untuk lupa sandi) | Kredensial SMTP Brevo (port `2525`). |
| `SUPABASE_URL`, `SUPABASE_SERVICE_KEY`, `SUPABASE_BUCKET_AVATARS`, `SUPABASE_BUCKET_DAMAGE` | Ya (untuk foto profil & Vision) | Object storage Supabase untuk gambar. |
| `REDIS_URL` | Sangat disarankan | URL Upstash Redis (`rediss://...`) setelah T6.2 selesai. |
| `FIREBASE_CREDENTIALS_JSON` | Ya (bila Sprint C aktif) | JSON Service Account Firebase (jangan simpan di git). |
| `INTERNAL_SYNC_TOKEN` | Ya (bila cron BMKG aktif) | Token acak untuk endpoint sinkronisasi BMKG. |
| `SENTRY_DSN` | Opsional | DSN Sentry untuk pelacakan error produksi. |

---

## 8. Perintah Verifikasi QA Standar

Agen penerus wajib menjalankan seluruh perintah berikut di akhir setiap sprint:

### Backend (dari direktori `backend/`)
```bash
server-django/bin/ruff check .
DATABASE_URL= server-django/bin/python manage.py makemigrations --check --dry-run
server-django/bin/python manage.py test
DEBUG=False SECRET_KEY="ganti-dengan-kunci-uji-minimal-50-karakter-acak-1234567890" DATABASE_URL= server-django/bin/python manage.py check --deploy
```

### Frontend (dari direktori `app/`)
```bash
/home/yotsubyte/flutter/bin/flutter analyze lib test 2>&1 | tail -15
/home/yotsubyte/flutter/bin/flutter test --reporter compact
/home/yotsubyte/flutter/bin/flutter build apk --debug
# Untuk kandidat rilis pameran (setelah T3.1–T3.3 selesai):
/home/yotsubyte/flutter/bin/flutter build apk --release \
  --dart-define=API_BASE_URL=https://pbp-sigap.vercel.app \
  --dart-define=ENABLE_DEMO_CONTROLS=true \
  --dart-define=MAP_TILE_KEY=KEY_CARTO_ANDA
```

---

## 9. Kriteria Selesai (Definition of Done — Versi Uji Coba & Pameran)

Aplikasi dinyatakan **siap uji coba lapangan & pameran** apabila seluruh poin berikut terpenuhi:
1. Seluruh tugas P0 (Sprint A, Sprint B, dan Sprint D inti) selesai dan `docs/implementation-progress.md` serta `docs/api-documentation.md` telah diperbarui.
2. Tidak ada lagi `com.example.sigap`, ikon Flutter bawaan, tombol/alur palsu, atau pesan error teknis yang bocor ke pengguna.
3. Halaman `/reset-password/`, `/privacy/`, `/terms/`, dan `/account-deletion/` dapat diakses di server produksi (HTTPS) tanpa error CSRF.
4. Seluruh tes otomatis backend & frontend lulus 100% dan APK rilis berhasil dibangun serta lolos daftar cek fisik Sprint E (`QA-01`–`QA-05`).
5. Semua perubahan telah di-commit rapi ke git tanpa menyertakan file rahasia (`.env`, `key.properties`, `*.jks`, kredensial service account).

