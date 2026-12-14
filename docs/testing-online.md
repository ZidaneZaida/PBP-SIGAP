# Panduan Testing Online SIGAP

Langkah agar backend Vercel + APK Android dapat diuji end-to-end.

**Target backend:** `https://pbp-sigap.vercel.app`
**Database produksi:** Neon Postgres (`ep-curly-cake-b3y4ptoa-pooler.c-4.ap-southeast-1.aws.neon.tech`)

---

## Status saat ini (2026-11-29)

| Komponen | Kondisi | Tindakan |
|---|---|---|
| Backend Vercel | 🔴 semua rute `500 FUNCTION_INVOCATION_FAILED` | Pasang `DATABASE_URL` + redeploy (Langkah 2–3) |
| `backend/api/requirements.txt` | ✅ sudah dipulihkan | — |
| Tabel `damage_reports` di Neon | ❌ belum ada | Migrasi (Langkah 4) |
| APK default backend | ✅ `https://pbp-sigap.vercel.app` | — |
| `DATABASE_URL` dibaca settings | ✅ sudah | — |

### Kenapa backend 500

Semua rute gagal termasuk `/` dan `/admin/`, jadi masalahnya bukan pada endpoint
tetapi saat Django start atau saat menghubungi database:

1. `backend/api/requirements.txt` (dipakai `@vercel/python` sebagai daftar dependensi)
   hilang saat restrukturisasi monorepo → sudah dibuat ulang dari `backend/requirements.txt`.
2. Sebelum perubahan ini, `config/settings.py` **selalu** memakai SQLite. Di Vercel
   filesystem bersifat read-only, sehingga setiap request yang menyentuh DB gagal.
   Kini `DATABASE_URL` dipakai bila ada, dan `REQUIRE_DATABASE_URL=True` membuat
   deployment gagal cepat dengan pesan jelas bila variabel itu lupa disetel.

---

## Langkah 1 — Siapkan environment Vercel

Di dashboard Vercel → Project → **Settings → Environment Variables** (Production):

| Nama | Nilai |
|---|---|
| `DATABASE_URL` | connection string Neon (mode *pooler*, `?sslmode=require`) |
| `SECRET_KEY` | string acak ≥ 50 karakter |
| `DEBUG` | `False` |
| `ALLOWED_HOSTS` | `pbp-sigap.vercel.app,.vercel.app` |
| `REQUIRE_DATABASE_URL` | `True` |
| `CORS_ALLOWED_ORIGINS` | origin web app bila ada (opsional untuk mobile) |
| `SUPABASE_URL` / `SUPABASE_SERVICE_KEY` | opsional; tanpa ini unggahan foto dilewati |
| `SUPABASE_BUCKET_DAMAGE` | `damage-reports` (buat bucket public-read) |

`SECRET_KEY` acak:

```bash
python3 -c "import secrets; print(secrets.token_urlsafe(64))"
```

> Jangan pernah commit nilai env ini. `.env` dan `.env.*` sudah diabaikan git.

---

## Langkah 2 — Migrasi database Neon

**Ini mengubah database produksi.** Jalankan hanya saat siap.

```bash
cd backend
DATABASE_URL='postgresql://...neon.tech/neondb?sslmode=require' \
  ./scripts/prepare_online_db.sh
```

Skrip menjalankan: cek koneksi → `migrate` → `seed_demo` (idempoten).

Bila akun demo tidak diinginkan di produksi:

```bash
SKIP_SEED=1 DATABASE_URL='...' ./scripts/prepare_online_db.sh
```

Cek hasilnya:

```bash
DATABASE_URL='...' ./server-django/bin/python manage.py showmigrations | grep '\[ \]'
# harus kosong
```

Migrasi yang relevan untuk SIGAP-Vision:
`damage_assessment.0001_initial`, `damage_assessment.0002_damagereport_client_report_id_and_more`.

---

## Langkah 3 — Redeploy

Commit + push (dilakukan oleh pemilik repo), lalu:

```bash
# bila memakai Vercel CLI
vercel --prod
```

Atau lewat dashboard: **Deployments → Redeploy** dengan *uncheck* "Use existing build cache"
agar `api/requirements.txt` yang baru ikut terpasang.

---

## Langkah 4 — Uji asap backend

```bash
cd backend
BASE_URL=https://pbp-sigap.vercel.app ./scripts/smoke_online.sh
```

Yang diperiksa: health, guides, kontak darurat, alerts, zona risiko, shelter TES,
heatmap kerusakan, dan bahwa riwayat laporan menolak tamu (401).

Alur penuh (membuat akun + laporan uji sungguhan):

```bash
SMOKE_FULL=1 BASE_URL=https://pbp-sigap.vercel.app ./scripts/smoke_online.sh
```

**Catatan:** `SMOKE_FULL=1` membuat akun `smoke+<timestamp>@sigap.test` dan satu
laporan "menunggu verifikasi" di database. Bersihkan bila tidak diinginkan:

```bash
DATABASE_URL='...' ./server-django/bin/python manage.py shell -c "
from apps.accounts.models import User
from apps.damage_assessment.models import DamageReport
DamageReport.objects.filter(user__email__startswith='smoke+').delete()
User.objects.filter(email__startswith='smoke+').delete()
print('dibersihkan')
"
```

---

## Langkah 5 — Build & pasang APK

APK default sudah menunjuk ke backend Vercel, jadi tidak perlu flag:

```bash
cd app
flutter build apk --release
# hasil: build/app/outputs/flutter-apk/app-release.apk
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

Untuk mengarahkan ke backend lain (mis. lokal):

```bash
flutter run --dart-define=API_BASE_URL=http://192.168.1.10:8000
```

---

## Langkah 6 — Skenario uji di perangkat

Butuh jaringan seluler/Wi-Fi dan **HP fisik** (BLE tidak jalan di emulator).

### 6.1 Akun

- Daftar akun baru dari aplikasi, **atau**
- Pakai akun seed (hanya bila `seed_demo` dijalankan):
  `warga@sigap.id` / `Password123!` dan `petugas@sigap.id` / `Password123!`

> Ganti sandi akun demo bila instance ini dipakai orang lain.

### 6.2 Pilar 1 — SIGAP-Vision

1. Beranda → **Pindai Kerusakan Rumah** → foto dinding/pilar.
2. Izinkan kamera & lokasi; analisis berjalan (masih classifier mock).
3. **Simpan Laporan** → muncul di Riwayat sebagai *Menunggu Sinkronisasi*.
4. Nyalakan internet → buka Riwayat → tombol sinkron (**↻**).
   Harapan: status berubah **Tersinkronisasi**, tidak ada galat.
5. Buka riwayat sekali lagi → **tidak ada duplikat** (uji idempotensi).
6. Buka tab **Peta → 🌊 Zona Tsunami** → titik heatmap muncul setelah laporan diverifikasi.

### 6.3 Verifikasi petugas (butuh akun officer)

Lewat API (aplikasi belum punya layar petugas):

```bash
TOKEN=$(curl -s -X POST https://pbp-sigap.vercel.app/api/auth/login/ \
  -H 'Content-Type: application/json' \
  -d '{"email":"petugas@sigap.id","password":"Password123!"}' | python3 -c "
import json,sys; print(json.load(sys.stdin)['data']['access'])")

curl -s https://pbp-sigap.vercel.app/api/officer/damage-reports/pending/ \
  -H "Authorization: Bearer $TOKEN"

curl -s -X PATCH https://pbp-sigap.vercel.app/api/officer/damage-reports/<ID>/verify/ \
  -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
  -d '{"approved": true, "note": "Cocok dengan foto."}'
```

Setelah verifikasi, `GET /api/damage-reports/heatmap/` harus memuat titik tersebut
(cache 30 detik dikosongkan otomatis).

### 6.4 Pilar 2 — Evakuasi

Beranda → mode darurat → **PANDUAN EVAKUASI KE SHELTER TES**. Harapan: daftar
shelter berasal dari server; matikan internet → tetap berfungsi dengan katalog bawaan.

### 6.5 Pilar 3 — Suar SOS

Beranda → **AKTIFKAN SUAR SOS OFFLINE**:

1. **Suar BLE** → izinkan Bluetooth → muncul notifikasi izin; perangkat lain
   memindai dan menemukan nama `SIGAP-SOS`.
2. **Sirene** → suara berulang; naikkan volume.
3. **Strobo** → lampu berkedip `... --- ...`.
4. **HENTIKAN SEMUA SUAR** → konfirmasi → semua berhenti.
5. Mode pesawat → ketiga fitur tetap bekerja (tidak butuh internet).

---

## Batasan yang masih ada

| Item | Dampak |
|---|---|
| Model ML belum ada | Hasil analisis masih simulasi (`isSimulation: true`), bukan AI sungguhan |
| BLE saat layar terkunci | BLE berhenti bila proses aplikasi dimatikan sistem (belum ada foreground service) |
| iOS | Izin & background mode sudah ada, belum diuji di perangkat |
| Belum ada CI | README menyebut `.github/workflows`, foldernya tidak ada di repo |
| Bucket Supabase | Tanpa `SUPABASE_*`, foto laporan tidak terunggah (laporan tetap tersimpan) |

---

## Jika masih 500

1. **Vercel → Deployments → Functions → Logs** — cari traceback Python.
2. Gejala umum:
   - `ImproperlyConfigured: DATABASE_URL wajib diisi` → env belum diset di Production.
   - `relation "damage_reports" does not exist` → Langkah 2 (migrasi) belum jalan.
   - `ModuleNotFoundError` → `api/requirements.txt` tidak terpasang; redeploy tanpa cache.
   - `could not connect to server` → connection string Neon salah/paused; buka Neon dashboard.
3. Uji cepat tanpa deploy:

   ```bash
   cd backend
   DATABASE_URL='...' ./server-django/bin/python manage.py check
   DATABASE_URL='...' ./server-django/bin/python manage.py shell -c \
     "from apps.damage_assessment.models import DamageReport; print(DamageReport.objects.count())"
   ```

---

## Build Rilis APK/AAB Pameran (signing + R8)

Rilis produksi/pameran memakai keystore upload sendiri. Tanpa `key.properties`,
build rilis tetap jalan dengan keystore DEBUG dan **tidak boleh diunggah ke Play Store**.

### 1. Buat upload keystore (sekali saja, simpan baik-baik)

```bash
keytool -genkey -v -keystore ~/sigap-upload.jks -storetype JKS \
  -keyalg RSA -keysize 2048 -validity 10000 -alias sigap
```

### 2. Buat `app/android/key.properties` (JANGAN di-commit)

```properties
storePassword=PASSWORD_ANDA
keyPassword=PASSWORD_ANDA
keyAlias=sigap
storeFile=/path/absolut/ke/../sigap-upload.jks
```

### 3. Build

```bash
# APK rilis untuk dipasang langsung (pameran)
flutter build apk --release --obfuscate --split-debug-info=build/symbols \
  --dart-define=API_BASE_URL=https://pbp-sigap.vercel.app \
  --dart-define=ENABLE_DEMO_CONTROLS=true \
  --dart-define=MAP_TILE_KEY=KEY_CARTO_ANDA

# AAB untuk Play Store (nama final wajib diganti dulu)
flutter build appbundle --release --obfuscate --split-debug-info=build/symbols
```

Simpan folder `build/symbols` — dibutuhkan untuk membaca stack trace hasil obfuscation.

### 4. Catatan
- `proguard-rules.pro` sudah memuat aturan keep untuk flutter_secure_storage, sqflite,
  flutter_ble_peripheral, camera, Firebase, permission_handler, geolocator, plus `-dontwarn`
  Play Core (deferred components tidak dipakai).
- Sebelum publikasi store: ganti Application ID (`com.example.sigap` ditolak Play Store),
  buat ulang `google-services.json` untuk ID final, lalu build AAB ulang.
- `MAP_TILE_KEY` = API key CARTO Basemaps. Tanpa flag ini peta memakai OSM publik
  (hanya untuk dev). Cara mendapat key dan semua kredensial lain yang belum diisi:
  `docs/setup-layanan-eksternal.md`.
