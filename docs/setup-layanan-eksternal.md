# Setup Layanan Eksternal SIGAP

Daftar akun/kredensial yang **tidak bisa dikerjakan kode** dan harus disiapkan manual sebelum
uji coba & pameran. Aplikasi dan backend tetap jalan tanpa ini (fallback), tetapi fitur terkait
tidak aktif sampai kredensial diisi.

> **Aturan rahasia:** jangan commit key, password, atau JSON kredensial. Backend memakai
> Environment Variables Vercel; aplikasi memakai `--dart-define` atau file yang sudah
> di-`.gitignore` (`key.properties`, `google-services.json`, `.env`).

## Checklist

| # | Layanan | Untuk fitur | Tempat diisi | Tanpa ini |
|---|---|---|---|---|
| 1 | Keystore upload | Signing rilis APK/AAB | `app/android/key.properties` | Rilis memakai keystore debug (tidak boleh ke Play Store) |
| 2 | CARTO Basemaps | Tile peta | `--dart-define=MAP_TILE_KEY` | Peta memakai OSM publik (hanya untuk dev) |
| 3 | Firebase (FCM) | Push peringatan gempa | `google-services.json` + env `FIREBASE_CREDENTIALS_JSON` | Push dilewati, log `FCM dilewati` |
| 4 | Supabase Storage | Foto profil & SIGAP-Vision | env `SUPABASE_*` | Unggahan foto dilewati |
| 5 | Brevo SMTP | Email lupa sandi | env `EMAIL_*` | Email hanya dicetak ke console server |
| 6 | cron-job.org | Gempa otomatis BMKG | env `INTERNAL_SYNC_TOKEN` + job cron | Endpoint sync `404`, gempa tidak masuk otomatis |
| 7 | Nama final + ikon | Application ID (T3.1) | `app/android/app/build.gradle.kts` | Tetap `com.example.sigap` (ditolak Play Store) |
| 8 | Kontak pengelola data | Halaman `/privacy/`, `/terms/`, `/account-deletion/` | env `LEGAL_CONTACT_*` | Halaman menampilkan `[EMAIL KONTAK]`; belum boleh dipakai di Play Console |
| – | Upstash Redis | Cache terdistribusi (T6.2) | – | **Ditunda ke v1.1**; belum ada kode `REDIS_URL` |

Setelah satu layanan diisi, jalankan bagian **Cek** di layanan tersebut.

---

## 1. Keystore upload (signing rilis)

Ikuti `docs/testing-online.md` § "Build Rilis APK/AAB Pameran": buat keystore dengan
`keytool -genkey ...`, lalu buat `app/android/key.properties`. Backup file `.jks` dan
password di tempat aman. Kehilangan keystore berarti aplikasi tidak bisa di-update di Play Store.

**Cek:** `apksigner verify --print-certs app/build/app/outputs/flutter-apk/app-release.apk`
tidak menampilkan `CN=Android Debug`.

## 2. CARTO Basemaps (tile peta)

Sejak 2026 CARTO **wajib** API key. Tanpa key, tile tetap dikirim tetapi diberi watermark
"API key required".

1. Buka https://carto.com/basemaps/apikey/ lalu **Request a key**. Gratis, tanpa akun, key
   dikirim lewat email.
2. Masuk dashboard (tautan login dikirim lewat email). Tambahkan restriction bila tersedia dan
   pantau kuota.
3. Build dengan key:
   ```bash
   flutter build apk --release --dart-define=MAP_TILE_KEY=KEY_ANDA
   ```
4. Kuota gratis per bulan (dijumlah untuk semua key): **non-komersial 5 juta** request tile,
   **komersial 1 juta**. Pemakaian pameran jauh di bawah batas ini.
5. Atribusi `© OpenStreetMap contributors, © CARTO` otomatis tampil di kedua peta lewat
   `ApiConfig.mapAttribution`. Jangan dihapus; wajib menurut
   [Basemaps Terms](https://carto.com/legal/basemap-terms/).

Key ikut tertanam di APK dan bisa dibaca orang yang membongkar APK. Ini berlaku untuk semua key
tile di aplikasi mobile; batasi dampaknya dengan restriction dan pemantauan kuota.

**Cek:** buka Peta Siaga. Gaya peta Voyager (warna lembut), tanpa watermark, dan label di kiri
bertuliskan `© OpenStreetMap contributors, © CARTO`. Bila label hanya
`© OpenStreetMap contributors`, key tidak ikut saat build.

## 3. Firebase (push notification)

1. Buka https://console.firebase.google.com lalu **Add project** (Analytics boleh dimatikan).
2. **Add app → Android** dengan package name **`com.example.sigap`** (harus sama persis dengan
   `applicationId`). Unduh `google-services.json` ke `app/android/app/`. Plugin Google
   Services otomatis aktif bila file ini ada.
3. **Project settings → Service accounts → Generate new private key** untuk mendapat file JSON.
   Isi env Vercel `FIREBASE_CREDENTIALS_JSON` dengan **isi** file tersebut dalam satu baris:
   ```bash
   python3 -c "import json,sys; print(json.dumps(json.load(open(sys.argv[1]))))" key.json
   ```
4. Redeploy backend.

Bila Application ID diganti (T3.1), ulangi langkah 2 untuk ID baru.

**Cek:** login di HP fisik, lalu di server jalankan `python manage.py send_test_alert`.
Notifikasi **[LATIHAN]** harus muncul.

## 4. Supabase Storage (foto)

1. Buka https://supabase.com lalu **New project** (region Singapore).
2. **Storage → New bucket**: buat `avatars` dan `damage-reports`, keduanya **Public**.
3. **Project Settings → API**: salin Project URL dan key `service_role` (bukan `anon`).
4. Isi env Vercel:

| Variabel | Nilai |
|---|---|
| `SUPABASE_URL` | `https://xxxx.supabase.co` |
| `SUPABASE_SERVICE_KEY` | key `service_role` (rahasia, hanya di server) |
| `SUPABASE_BUCKET_AVATARS` | `avatars` (default) |
| `SUPABASE_BUCKET_DAMAGE` | `damage-reports` (default) |

**Cek:** ganti foto profil di aplikasi. File baru harus muncul di bucket `avatars`.

## 5. Brevo SMTP (lupa sandi)

1. Daftar di https://www.brevo.com, lalu verifikasi email pengirim di **Senders & IP**.
2. **SMTP & API → SMTP**: salin *Login* dan buat *SMTP key*.
3. Isi env Vercel:

| Variabel | Nilai |
|---|---|
| `EMAIL_HOST` | `smtp-relay.brevo.com` |
| `EMAIL_PORT` | `2525` (default) |
| `EMAIL_HOST_USER` | Login SMTP Brevo |
| `EMAIL_HOST_PASSWORD` | SMTP key |
| `DEFAULT_FROM_EMAIL` | `SIGAP <email-terverifikasi@domain>` |
| `PUBLIC_BASE_URL` | `https://pbp-sigap.vercel.app` (dipakai untuk tautan reset) |
| `CSRF_TRUSTED_ORIGINS` | `https://pbp-sigap.vercel.app` |

Backend otomatis memakai SMTP bila `EMAIL_HOST` dan `EMAIL_HOST_USER` terisi; selain itu email
hanya dicetak ke console.

**Cek:** pakai Lupa Sandi di aplikasi. Email harus masuk dan tautan `/reset-password/` bisa dipakai.

## 6. cron-job.org (sinkronisasi gempa BMKG)

1. Buat token dengan `python3 -c "import secrets; print(secrets.token_urlsafe(32))"`, isi ke
   env Vercel `INTERNAL_SYNC_TOKEN`, lalu redeploy.
2. Daftar di https://cron-job.org lalu **Create cronjob**:
   - URL: `https://pbp-sigap.vercel.app/api/internal/sync-bmkg/`
   - Jadwal: setiap **1 menit**
   - **Advanced**: request method `POST`, header `X-Internal-Token: <token>`
3. Simpan, lalu periksa tab **History**.

**Cek:**
```bash
curl -X POST -H "X-Internal-Token: TOKEN" https://pbp-sigap.vercel.app/api/internal/sync-bmkg/
```
Respons `200` berisi `created`/`skipped`. `403` berarti token salah; `404` berarti env belum diisi.

## 7. Nama final, Application ID & ikon (T3.1)

Ditunda sampai nama final. Saat sudah diputuskan: ganti `applicationId`/`namespace`, label dan
ikon launcher, buat ulang `google-services.json` (langkah 3), lalu build AAB ulang.
Application ID tidak bisa diganti setelah terbit di Play Store.

## 8. Kontak pengelola data (halaman legal)

Halaman `/privacy/`, `/terms/`, dan `/account-deletion/` sudah aktif, tetapi email kontaknya
masih placeholder `[EMAIL KONTAK]`. Play Console mewajibkan kontak privasi, dan pengguna yang
sudah uninstall hanya bisa meminta hapus akun lewat email ini.

1. Siapkan email tim yang benar-benar dibaca (boleh sama dengan pengirim Brevo).
2. Isi env Vercel lalu redeploy:

| Variabel | Nilai |
|---|---|
| `LEGAL_CONTACT_NAME` | Nama tim, misalnya `Tim SIGAP, [kampus/kelas]` (default `Tim SIGAP`) |
| `LEGAL_CONTACT_EMAIL` | Email kontak (default placeholder `[EMAIL KONTAK]`) |
| `LEGAL_EFFECTIVE_DATE` | Tanggal berlaku, ganti bila isi halaman diubah (default `7 Desember 2026`) |

3. Baca ulang isi ketiga halaman. Teksnya disusun dari perilaku kode saat ini, bukan ditinjau
   ahli hukum. Tinjauan hukum (UU PDP 27/2022) disarankan sebelum publikasi store.
4. Di Play Console, isi URL kebijakan privasi `https://pbp-sigap.vercel.app/privacy/` dan URL
   hapus akun `https://pbp-sigap.vercel.app/account-deletion/`.

**Cek:** buka `https://pbp-sigap.vercel.app/privacy/`. Bagian Kontak menampilkan email asli,
bukan `[EMAIL KONTAK]`.

---

## Build pameran lengkap

Setelah langkah 1–6 selesai:

```bash
cd app
flutter build apk --release --obfuscate --split-debug-info=build/symbols \
  --dart-define=API_BASE_URL=https://pbp-sigap.vercel.app \
  --dart-define=ENABLE_DEMO_CONTROLS=true \
  --dart-define=MAP_TILE_KEY=KEY_CARTO_ANDA
```

