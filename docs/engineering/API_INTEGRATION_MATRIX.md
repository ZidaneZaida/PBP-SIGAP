# API_INTEGRATION_MATRIX — SIGAP

**Baseline:** commit `6dc8491` · **Tanggal:** 4 Desember 2026
**Sumber data:** `PROJECT_AUDIT.md`

## Konvensi

| Kolom | Arti |
|---|---|
| **Integ.** | `I` Integrated · `P` Partially · `N` Not Integrated · `C` Contract Mismatch · `U` Unverified |
| **QA** | `Not Started` · `In Progress` · `Implemented` · `QA Failed` · `QA Passed` · `Blocked` |
| **Prio** | P0 Critical · P1 High · P2 Medium · P3 Low |
| **Konsumen** | `APP` aplikasi warga · `OPS` panel petugas · `EDT` panel editor · `NULL` belum ditetapkan |
| **Client?** | `ya` ada referensi kode Flutter · `tidak` tanpa referensi |

**Catatan kritis:** `Integ. = N` pada operasi `OPS`/`EDT` **bukan cacat** bila konsumennya
memang bukan aplikasi warga. Konsumen harus diputuskan sebelum operasi itu dijadwalkan.
Denominator 58 tidak berubah oleh keputusan tersebut.

**Semua status QA saat ini `Not Started`** kecuali yang `Blocked`. Tidak ada modul yang
`QA Passed` atau `Completed`.

---

## 1. Accounts & Auth — 15 operasi

| # | Method | Path | Konsumen | Client? | Integ. | QA | Prio | Dep. | Catatan |
|---:|---|---|---|---|---|---|---|---|---|
| 1 | POST | `auth/register/` | APP | ya | **C** | Not Started | **P0** | — | Client tidak kirim `password_confirm`; serializer wajib |
| 2 | POST | `auth/login/` | APP | ya | P | Not Started | **P0** | 1 | Tidak ada refresh otomatis |
| 3 | POST | `auth/token/refresh/` | APP | tidak | N | Not Started | **P0** | 2 | `ApiConfig.refresh` ada, 0 pemakaian |
| 4 | POST | `auth/logout/` | APP | ya | P | Not Started | P0 | 2,3 | Kewajiban auth perlu dikonfirmasi; perilaku token diblacklist undocumented |
| 5 | POST | `auth/password/reset/` | APP | tidak | N | Not Started | P2 | 2 | Belum ada layar |
| 6 | POST | `auth/password/reset/confirm/` | APP | tidak | N | Not Started | P2 | 5 | Alur deep link belum ada |
| 7 | POST | `auth/password/change/` | APP | tidak | N | Not Started | P1 | 2 | Pengaturan belum terhubung |
| 8 | GET | `me/` | APP | ya (service) | P | Not Started | **P0** | 2 | `getProfile()` tanpa pemanggil layar |
| 9 | PATCH | `me/` | APP | tidak | N | Not Started | P1 | 8 | `profile_screen` klaim "berhasil" tanpa save |
| 10 | DELETE | `me/` | APP | tidak | N | Not Started | P3 | 8 | Perlu keputusan produk |
| 11 | POST | `me/upload-photo/` | APP | tidak | N | Not Started | P2 | 8 | Tanpa konstanta di `ApiConfig`; `BE-C1` merusak kontrak |
| 12 | GET | `me/preferences/` | APP | tidak | N | Not Started | P1 | 2 | 0 pemakaian |
| 13 | PATCH | `me/preferences/` | APP | tidak | N | Not Started | P1 | 12 | 0 pemakaian |
| 14 | POST | `me/device-token/` | APP | tidak | N | Not Started | P2 | 2 | FCM tidak aktif |
| 15 | DELETE | `me/device-token/` | APP | tidak | N | Not Started | P3 | 14 | — |

**Gate modul Auth:** registrasi dari **layar asli** (bukan curl) sampai bisa login kembali;
sesi mati 60 menit tertangani; ganti akun tidak membawa data akun sebelumnya.

---

## 2. Alerts / BMKG — 6 operasi

| # | Method | Path | Konsumen | Client? | Integ. | QA | Prio | Dep. | Catatan |
|---:|---|---|---|---|---|---|---|---|---|
| 16 | GET | `alerts/` | APP | ya | U | Not Started | P1 | — | Dipakai tab Peringatan (aktif + riwayat `days=30`) |
| 17 | GET | `alerts/latest/` | APP | tidak | N | Not Started | **P0** | — | App masih bypass ke BMKG `autogempa.json` |
| 18 | GET | `alerts/<uuid>/` | APP | tidak | N | Not Started | P1 | 17 | — |
| 19 | GET | `officer/alerts/` | OPS | tidak | N | Blocked | P2 | Keputusan konsumen | — |
| 20 | POST | `officer/alerts/` | OPS | tidak | N | Blocked | P2 | Keputusan konsumen | — |
| 21 | PATCH | `officer/alerts/<uuid>/` | OPS | tidak | N | Blocked | P2 | 20 | — |

**Temuan semantik:** `autogempa` (app) ≠ `gempadirasakan` (backend). Feed berbeda makna dan
wilayah. **Kegagalan feed bukan bukti kondisi aman.**

---

## 3. Common — 2 operasi

| # | Method | Path | Konsumen | Client? | Integ. | QA | Prio | Dep. | Catatan |
|---:|---|---|---|---|---|---|---|---|---|
| 22 | GET | `health/` | APP/OPS | tidak | N | Not Started | P2 | — | Kandidat cek konektivitas app |

---

## 4. Damage Assessment / Vision — 6 operasi

| # | Method | Path | Konsumen | Client? | Integ. | QA | Prio | Dep. | Catatan |
|---:|---|---|---|---|---|---|---|---|---|
| 24 | GET | `damage-reports/` | APP | ya | U | Not Started | P1 | 2 | — |
| 25 | POST | `damage-reports/` | APP | ya | U | Not Started | P1 | 2,24 | Idempotensi terbukti via curl; belum E2E Flutter |
| 26 | GET | `damage-reports/my/` | APP | ya | U | Not Started | P1 | 2 | Isolasi antar-akun belum diuji |
| 27 | GET | `damage-reports/heatmap/` | APP | ya | U | Not Started | P1 | 25 | Agregasi terbukti 0→1 via curl |
| 28 | GET | `officer/damage-reports/pending/` | OPS | tidak | U | Not Started | P1 | Keputusan konsumen | Tanpa UI; teruji via curl |
| 29 | PATCH | `officer/damage-reports/<uuid>/verify/` | OPS | tidak | U | Not Started | P1 | 28 | Sama; `403` untuk warga terbukti |

**Prasyarat:** sesi stabil + fixture terkontrol. Classifier ML masih simulasi (dilabeli jujur).

---

## 5. Family — 13 operasi

| # | Method | Path | Konsumen | Client? | Integ. | QA | Prio | Dep. | Catatan |
|---:|---|---|---|---|---|---|---|---|---|
| 30 | POST | `family/groups/` | APP | tidak | N | Not Started | P1 | 2 | Layar 100% mock |
| 31 | GET | `family/my-groups/` | APP | tidak | N | Not Started | P1 | 30 | — |
| 32 | POST | `family/join/` | APP | tidak | N | Not Started | P1 | 30 | — |
| 33 | GET | `family/groups/<uuid>/members/` | APP | tidak | N | Not Started | P1 | 31 | — |
| 34 | GET | `family/groups/<uuid>/pending/` | APP | tidak | N | Not Started | P1 | 33 | — |
| 35 | POST | `.../members/<uuid>/approve/` | APP | tidak | N | Not Started | P1 | 34 | Perlu analisis `select_for_update` |
| 36 | POST | `.../members/<uuid>/reject/` | APP | tidak | N | Not Started | P1 | 34 | — |
| 37 | DELETE | `.../members/<uuid>/` | APP | tidak | N | Not Started | P1 | 33 | — |
| 38 | POST | `.../transfer-admin/` | APP | tidak | N | Not Started | P1 | 33 | Risiko grup tanpa admin |
| 39 | POST | `.../status/` | APP | tidak | N | Not Started | P1 | 31 | Privasi lokasi perlu keputusan |
| 40 | POST | `.../regenerate-invite/` | APP | tidak | N | Not Started | P2 | 30 | — |
| 41 | DELETE | `.../leave/` | APP | tidak | N | Not Started | P1 | 31 | Tidak boleh meninggalkan grup tanpa pengelola |
| 42 | DELETE | `family/groups/<uuid>/` | APP | tidak | N | Not Started | P1 | 30 | Aksi destruktif — wajib konfirmasi |

**Gate modul Family:** dua warga + satu nonanggota; status terbaca ulang dari DB; nonanggota
tidak memperoleh data; transfer admin tidak meninggalkan grup tanpa pengelola.

---

## 6. Guides — 2 operasi

| # | Method | Path | Konsumen | Client? | Integ. | QA | Prio | Dep. | Catatan |
|---:|---|---|---|---|---|---|---|---|---|
| 43 | GET | `emergency-contacts/` | APP | tidak | N | Not Started | P1 | Fixture | Home hardcoded; seed unverified → `[]` |
| 44 | GET | `guides/` | APP | tidak | N | Not Started | P1 | Fixture | Buku Saku statis |

**Jangan** memverifikasi kontak nyata massal. Pakai fixture sintetis. Data belum terverifikasi
tidak boleh tampil sebagai resmi.

---

## 7. Map — 8 operasi

| # | Method | Path | Konsumen | Client? | Integ. | QA | Prio | Dep. | Catatan |
|---:|---|---|---|---|---|---|---|---|---|
| 45 | GET | `map/nearby/` | APP | tidak | N | Not Started | P2 | — | 0 pemakaian |
| 46 | GET | `map/risk-zones/` | APP | ya | P | Not Started | P1 | — | `catch → []` menutupi gagal |
| 47 | GET | `assistance-points/` | APP | tidak | N | Not Started | P1 | Fixture | Seed unverified → `[]` |
| 48 | GET | `shelters/tsunami/` | APP | ya | P | Not Started | P1 | Fixture, 47 | `mergeWithDefaults` menutupi server kosong |
| 49 | POST | `officer/assistance-points/` | OPS | tidak | N | Blocked | P2 | Keputusan konsumen | — |
| 50 | PATCH | `officer/assistance-points/<uuid>/` | OPS | tidak | N | Blocked | P2 | 49 | — |
| 51 | POST | `officer/risk-zones/` | OPS | tidak | N | Blocked | P2 | Keputusan konsumen | — |
| 52 | PATCH | `officer/risk-zones/<uuid>/` | OPS | tidak | N | Blocked | P2 | 51 | — |

---

## 8. News — 6 operasi

| # | Method | Path | Konsumen | Client? | Integ. | QA | Prio | Dep. | Catatan |
|---:|---|---|---|---|---|---|---|---|---|
| 53 | GET | `news/` | APP | tidak | N | Not Started | P2 | — | Tidak ada layar berita |
| 54 | GET | `news/<str:key>/` | APP | tidak | N | Not Started | P2 | 53 | — |
| 55 | GET | `editor/news/` | EDT | tidak | N | Blocked | P2 | Keputusan konsumen | — |
| 56 | POST | `editor/news/` | EDT | tidak | N | Blocked | P2 | — | — |
| 57 | PATCH | `editor/news/<uuid>/` | EDT | tidak | N | Blocked | P2 | 56 | — |
| 58 | DELETE | `editor/news/<uuid>/` | EDT | tidak | N | Blocked | P2 | 56 | — |

---

## 9. Alur tanpa endpoint backend (di luar denominator 58)

| Alur | Status | Catatan |
|---|---|---|
| Suar SOS / dispatch ke BPBD | **Backend Missing** — keputusan terbuka | UI mengklaim terkirim (`home_screen.dart:309`, `:547`) tanpa transmisi |
| Cuaca beranda | **Backend Missing** | `'29°C · Cerah Berawan'` hardcoded `:993` |
| Koordinat GPS beranda | **Backend Missing** | Hardcoded `:277` |
| BLE / sirene / strobo | Tidak butuh backend | 100% lokal, sah |
| Classifier kerusakan | Simulasi | Dilabeli `isSimulation: true` |

---

## 10. Rekap

Dihitung dari 58 baris tabel di atas (§1–§8).

| Integ. | Jumlah |
|---|---:|
| I — Integrated dengan bukti E2E | **0** |
| P — Partially Integrated (#2, #4, #8, #46, #48) | 5 |
| N — Not Integrated | 46 |
| C — Contract Mismatch (#1) | 1 |
| U — Unverified (#24–#29) | 6 |
| **Total** | **58** |

| Client? | Jumlah |
|---|---:|
| ya (#1, #2, #4, #8, #24, #25, #26, #27, #46, #48) | 10 |
| tidak | 48 |

| QA | Jumlah |
|---|---:|
| Not Started | 47 |
| Blocked (keputusan konsumen / dependensi) | 11 |
| QA Passed | 0 |
| Completed | 0 |

**Tafsir yang benar:** dari 10 operasi yang punya referensi client, **1 mismatch**, **5 partial**,
**4 unverified** (hanya #25–27; #24 GET koleksi belum diberi bukti), dan **0** memenuhi definisi
Integrated dengan bukti E2E.

| 23 | GET | `dashboard/` | APP | tidak | N | Not Started | P2 | — | 0 pemakaian; cuaca home hardcoded |

**Keluarga — bukti Flutter lokal:** `GET /api/family/my-groups/` dan `POST /api/family/groups/` diuji di transport repository. Inbox tanpa grup dan tampilan anggota diuji pada widget dengan respons sintetis; E2E browser belum diverifikasi.

Beranda: GET `/api/weather/` diuji melalui view lokal; bukan peringatan bencana. Profil: GET/PATCH `/api/me/`; Pengaturan: GET/PATCH `/api/me/preferences/`. Bukti dua sesi belum ada.

Push peringatan: backend parsial; token Flutter, izin OS/browser, pengiriman latar belakang dan pembukaan detail belum terverifikasi.

Pemilih lokasi Peta/Keluarga memakai preferensi akun; koordinat manual bukan bukti posisi perangkat. Uji GPS fisik masih terbuka.
