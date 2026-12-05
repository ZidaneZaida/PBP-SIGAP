# IMPLEMENTATION_PROGRESS — SIGAP

**Baseline:** commit `6dc8491` · **Dibuat:** 4 Desember 2026
**Rujukan:** `PROJECT_AUDIT.md`, `API_INTEGRATION_MATRIX.md`, `INTEGRATION_ROADMAP.md`, `QA_STRATEGY.md`

> Dokumen ini adalah **satu-satunya** sumber kebenaran status. Dokumen lama
> (`docs/implementation-progress.md`) **tidak** diwarisi: status lulus di sana tidak memiliki
> bukti QA dan tidak dipakai lagi.

---

## Cara mengisi

| Kolom | Isi |
|---|---|
| **Impl.** | `Not Started` · `In Progress` · `Implemented` |
| **QA** | `Not Started` · `In Progress` · `QA Failed` · `QA Passed` · `Blocked` |
| **Modul** | `Completed` hanya setelah semua checklist §Gate terpenuhi |
| **Bukti** | Tautan file/screenshot/commit — **wajib** untuk `QA Passed` |

Aturan: `Implemented` ≠ `QA Passed`. `QA Passed` tanpa bukti = tidak sah.

---

## Status per modul

| Modul | Tahap | Impl. | QA | Blocker | Bukti | Diperbarui |
|---|---|---|---|---|---|---|
| Fondasi & dokumentasi | 0 | `Implemented` | `Not Started` | — | 6 dokumen `docs/engineering/` | 2026-12-04 |
| Auth & sesi | 1 | `Not Started` | `Not Started` | — | — | — |
| Alerts / BMKG | 2 | `Not Started` | `Not Started` | Keputusan produk SOS; #17 masih bypass | `test/alert_repository_test.dart`, `test/alert_e2e_test.dart` | 2026-12-04 |
| Vision & verifikasi | 3 | `Not Started` | `Not Started` | Tahap 1 | — | — |
| Peta & evakuasi | 3 | `Not Started` | `Not Started` | Tahap 1, fixture | — | — |
| Keluarga | 4 | `In Progress` | `Not Started` | Undangan+alias belum ada UI E2E browser | 25 test backend, `test/family_repository_test.dart` | 2026-12-05 |
| Beranda / Tindakan cepat | 3 | `In Progress` | `Not Started` | Tahap 2–3 belum dimulai | Teks klaim P0 diperbaiki | 2026-12-04 |
| Konten & profil | 5 | `Not Started` | `Not Started` | Tahap 1 | — | — |
| Operasi petugas (OPS) | 2–5 | `Not Started` | `Blocked` | Konsumen belum ditetapkan | — | — |
| Operasi editor (EDT) | 5 | `Not Started` | `Blocked` | Konsumen belum ditetapkan | — | — |
| Staging & rilis | 6 | `Not Started` | `Not Started` | Tahap 1–5 | — | — |

---

## Checklist gate per modul

Disalin dari `QA_STRATEGY.md` §8. Isi saat modul diselesaikan.

### Auth & sesi (Tahap 1)

- [ ] Endpoint terintegrasi: #1, #2, #3, #4, #7, #8, #9
- [ ] Contract sesuai (termasuk `password_confirm`)
- [ ] Unit test lulus
- [ ] Integration test lulus
- [ ] API test lulus
- [ ] Frontend integration test lulus
- [ ] E2E Auth (4 skenario) lulus
- [ ] Security: token, 401/403, ganti akun
- [ ] Regression Vision/Peta/Evakuasi lulus
- [ ] Tidak ada bug Critical/High terbuka
- [ ] Dokumentasi diperbarui

### Alerts / BMKG (Tahap 2)

- [x] #16 `alerts/` terintegrasi: tab Peringatan memuat peringatan aktif + riwayat 30 hari
- [ ] Endpoint terintegrasi: #17, #18
- [ ] Tidak ada gempa fiktif tampil sebagai aktual (kartu statis & `fallbackPadang` masih ada)
- [x] "Tidak ada alert" ≠ "gagal memuat" (UI membedakan 3 kondisi)
- [ ] Tidak ada klaim SOS/SMS/petugas tanpa mekanisme nyata
- [ ] E2E Alerts (4 skenario) lulus — baru 2 dari 4 (aktif + 30 hari)
- [ ] Regression auth lulus
- [x] Dokumentasi diperbarui (`api-documentation.md` §4)

### Vision & verifikasi (Tahap 3)

- [ ] Endpoint terintegrasi: #24–29
- [ ] Idempotensi retry terbukti dari Flutter
- [ ] Isolasi antar-akun terbukti
- [ ] Heatmap hanya dari laporan terverifikasi
- [ ] Konkurensi verifikasi dianalisis
- [ ] E2E Vision (6 skenario) lulus
- [ ] Regression auth/alerts lulus
- [ ] Dokumentasi diperbarui

### Peta & evakuasi (Tahap 3)

- [ ] Endpoint terintegrasi: #46, #47, #48
- [ ] Kosong vs gagal dibedakan
- [ ] Sumber shelter (server/fallback) dapat dibedakan
- [ ] Regression rilis map lulus
- [ ] Dokumentasi diperbarui

### Keluarga (Tahap 4)

- [x] Model `FamilyInvitation` (undangan terarah) + `MemberAlias` (panggilan pribadi)
- [x] Migrasi `family.0002` (aditif, tanpa data loss)
- [x] API undangan: buat / inbox / terima / tolak / batalkan
- [x] API alias: PUT per (grup, pemanggil, target)
- [x] Terima undangan atomik (`select_for_update`) — klik ganda = 1 keanggotaan
- [x] Isolasi per-pengamat: alias Rani tidak terlihat Dika (terbukti test + E2E)
- [x] Panel Flutter `FamilyInvitePanel` + salin ID SIGAP
- [ ] Hubungkan daftar anggota nyata di `keluarga_screen.dart` (masih mock)
- [ ] Hapus alur "tambah keluarga via WhatsApp" yang menambah kartu lokal
- [ ] Integrasi status keselamatan nyata (Saya Aman / Butuh bantuan)
- [ ] `need_help_count` memakai status terbaru, bukan "pernah"
- [ ] E2E browser dua sesi (belum dijalankan)
- [x] Dokumentasi diperbarui (`api-documentation.md` §7.1)

### Konten & profil (Tahap 5)

- [ ] Endpoint terintegrasi: #11–15, #22, #23, #43–45, #53, #54
- [ ] Semua hardcoded dihapus dari layar produksi
- [ ] `BE-C1` (400 pada `UploadPhotoView`) diperbaiki
- [ ] Validasi upload (MIME, ukuran) terbukti
- [ ] E2E Konten/Profil (4 skenario) lulus
- [ ] Regression keluarga/vision lulus
- [ ] Dokumentasi diperbarui

### Operasi petugas (OPS)

- [ ] Konsumen ditetapkan pemilik produk
- [ ] Otorisasi lintas-role terbukti (403 untuk citizen)
- [ ] Rate limit terpisah dipertimbangkan
- [ ] `AuditLog` tercatat untuk aksi sensitif
- [ ] Dokumentasi diperbarui

### Operasi editor (EDT)

- [ ] Konsumen ditetapkan pemilik produk
- [ ] Otorisasi lintas-role terbukti
- [ ] Dokumentasi diperbarui

### Staging & rilis (Tahap 6)

- [ ] Penyebab 500 Vercel teridentifikasi & diperbaiki
- [ ] Staging terisolasi terbukti
- [ ] Regression penuh lulus
- [ ] Uji perangkat fisik (kamera, BLE, izin, mode pesawat) lulus
- [ ] Uji konkurensi PostgreSQL lulus
- [ ] Security staging lulus
- [ ] Rollback terdokumentasi
- [ ] Rilis disetujui pemilik modul + QA

---

## Log keputusan

| Tanggal | Keputusan | Alasan |
|---|---|---|
| 2026-12-04 | Status lama di `docs/implementation-progress.md` tidak diwarisi | Tidak ada bukti QA; standar baru mewajibkan bukti |
| 2026-12-04 | `Implemented` dipisah dari `QA Passed` | Mencegah klaim selesai tanpa pengujian |
| 2026-12-04 | Fixture QA wajib sintetis | Menghindari memverifikasi data operasional nyata hanya agar UI terisi |
| 2026-12-04 | Klaim keselamatan UI diturunkan ke apa yang terbukti (Tahap 1 P0) | SOS/ping/pesan/rute/ETA/jarak statis adalah overclaim tanpa mekanisme di belakangnya |
| 2026-12-04 | Alias keluarga bersifat per-pengamat, bukan label grup | "Adik"/"Ibu" ditentukan tiap anggota untuk dirinya sendiri, seperti menyimpan nama kontak; bukan penentuan identitas atau hak akses |

---

## Blocker terbuka

| ID | Blocker | Menunggu | Modul terdampak |
|---|---|---|---|
| BLK-01 | Keputusan produk: SOS dispatch nyata atau suar lokal | Pemilik produk | Alerts/SOS, Beranda |
| BLK-02 | Konsumen operasi `officer/*` belum ditetapkan | Pemilik produk | Vision, Alerts, Map (OPS) |
| BLK-03 | Konsumen operasi `editor/*` belum ditetapkan | Pemilik produk | News (EDT) |
| BLK-04 | Kewenangan verifikasi kontak & shelter operasional | Pemilik produk / BPBD | Guides, Map |
| BLK-05 | Backend Vercel 500 | Teknis | Staging & rilis |

---

## Bug yang tercatat

Belum ada bug yang dicatat melalui proses QA formal. Temuan audit (TD-01 … TD-15, SEC-01 …
SEC-12) tercatat di `PROJECT_AUDIT.md` dan akan dipindahkan ke tabel ini saat mulai dikerjakan.

| ID | Modul | Severity | Ringkasan | Status |
|---|---|---|---|---|
| — | — | — | — | — |

### Keluarga berbasis ID — In Progress (working tree e986f01)

Regresi Flutter lokal: `cd app && flutter test --no-pub --dart-define=API_BASE_URL=http://127.0.0.1:8000` — 87 lulus, 1 dilewati. Test navigasi sempat gagal karena timer request menunggu penyimpanan sesi; fixture SharedPreferences diinisialisasi, assertion navigasi dipertahankan. `test/keluarga_screen_test.dart` memakai transport HTTP uji: penerima tanpa grup melihat undangan tanpa membaca anggota; anggota melihat alias dari respons. Bukan bukti browser. Gate dua profil, isolasi akun setelah login ulang, status lintas Beranda/Keluarga dan kegagalan jaringan belum ditutup.

### Pembersihan nilai contoh Beranda/Profil/Pengaturan — In Progress
Respons BMKG dan view cuaca lokal diverifikasi. Flutter pada perubahan ini: 82 lulus, 1 dilewati, 5 gagal (widget Beranda, Profil, Pengaturan, rute keluarga lama dan navigasi). Belum layak dirilis.

### Notifikasi bencana — In Progress
Uji sintetis: `cd backend && DATABASE_URL=sqlite:///:memory: FIREBASE_CREDENTIALS_JSON= server-django/bin/python manage.py test apps.notifications.test_fcm --noinput`. Transport FCM tiruan; bukan bukti delivery. Belum ada ingest peringatan resmi otomatis atau E2E perangkat.

Lokasi — In Progress: migrasi accounts.0002_location_method; 18 test akun/keluarga backend, 14 test repository/widget keluarga Flutter lulus. Belum ada bukti E2E GPS atau pin manual.
