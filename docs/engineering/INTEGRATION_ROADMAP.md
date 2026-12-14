# INTEGRATION_ROADMAP — SIGAP

**Baseline:** commit `6dc8491` · **Tanggal:** 4 Desember 2026
**Rujukan:** `PROJECT_AUDIT.md`, `API_INTEGRATION_MATRIX.md`

## Prinsip urutan

Urutan ditentukan oleh **dependensi fungsional**, bukan urutan folder. Login adalah prasyarat
hampir semua alur beridentitas, dan kontrak auth cacat harus dibereskan lebih dulu. Klaim
keselamatan (SOS, peringatan) diprioritaskan karena menyangkut nyawa, walau kodenya kecil.

**Estimasi** memakai satuan **hari kerja engineer tunggal** (perencanaan, implementasi, test,
dokumentasi). Angka bersifat perkiraan perencanaan, bukan komitmen.

---

## Tahap 0 — Baseline & kesiapan QA

| Item | Isi |
|---|---|
| **Tujuan** | Membekukan baseline, menetapkan konsumen per operasi, menyiapkan lingkungan uji terisolasi |
| **Modul** | Lintas modul (dokumentasi + tooling) |
| **Endpoint** | Seluruh 58 (pemetaan konsumen) |
| **FE terdampak** | — |
| **Dependensi** | — |
| **BE dibutuhkan** | Tidak ada perubahan kode |
| **FE dibutuhkan** | Tidak ada perubahan kode |
| **Migrasi** | Tidak ada |
| **Security** | Pastikan `ALLOW_REMOTE_TESTS=False` eksplisit untuk produksi |
| **Kasus uji** | Tidak ada (setup) |
| **Acceptance** | (a) Setiap operasi punya baris matriks berisi konsumen + prioritas; (b) DB test terisolasi terbukti tidak menulis ke DB dev; (c) prosedur env terdokumentasi |
| **Risiko & mitigasi** | Matriks basi → tetapkan tanggal tinjau ulang; DB test bocor ke dev → cek nama DB dan host sebelum run |
| **Complexity** | Sedang · **~2 hari** |
| **DoD** | Enam dokumen disetujui; fixture QA sintetis tersedia; tidak ada `QA Passed` diberikan di tahap ini |

---

## Tahap 1 — Auth, kontrak, dan siklus sesi · P0

| Item | Isi |
|---|---|
| **Tujuan** | Registrasi dan login berjalan dari **layar asli**; sesi dapat diperpanjang dan diakhiri bersih |
| **Modul** | `accounts`, `auth` |
| **Endpoint** | #1 register, #2 login, #3 refresh, #4 logout, #7 password/change, #8 GET me, #9 PATCH me |
| **FE terdampak** | `register_screen.dart`, `login_screen.dart`, `auth_service.dart`, `api_client.dart`, `token_manager.dart`, `pengaturan_screen.dart` (logout) |
| **Dependensi** | Tahap 0 |
| **BE dibutuhkan** | Konfirmasi kewajiban auth `LogoutView`; dokumentasikan perilaku token yang sudah diblacklist. **Serializer tidak boleh dilemahkan** — perbaiki di sisi client. |
| **FE dibutuhkan** | Kirim `password_confirm` (atau samakan kontrak lewat kesepakatan tertulis); tambah jalur refresh; tangani `401` terpusat; perbaiki `UserModel` round-trip; pertimbangkan secure storage |
| **Migrasi** | Tidak ada |
| **Security** | Token plaintext (SEC-02) dan tanpa refresh (SEC-03), keduanya P0 |
| **Kasus uji** | Register valid/invalid (password beda, email duplikat, email tidak valid); login valid/invalid; refresh token valid/kedaluwarsa/diblacklist; logout; `me` dengan/tanpa token; ganti akun |
| **Acceptance** | Daftar dari UI → login → tutup app → tetap login → paksa token kedaluwarsa → app refresh atau logout bersih → logout → login akun B → tidak ada data akun A |
| **Risiko & mitigasi** | Perubahan kontrak memecah klien lain → cek konsumen; refresh race → satu antrean refresh; regresi alur beridentitas → regression penuh di akhir tahap |
| **Complexity** | Sedang · **~4 hari** |
| **DoD** | Semua kasus uji hijau; regression Vision/Peta/Evakuasi tidak rusak; dokumentasi diperbarui |

---

## Tahap 2 — Integritas informasi darurat · P0

| Item | Isi |
|---|---|
| **Tujuan** | Tidak ada informasi keselamatan fiktif; "tidak diketahui" dibedakan dari "aman" |
| **Modul** | `alerts`, layar Peringatan, Beranda, Splash |
| **Endpoint** | #16 alerts, #17 alerts/latest, #18 alerts/<uuid> |
| **FE terdampak** | `peringatan_screen.dart`, `home_screen.dart`, `splash_screen.dart`, `core/services/bmkg_service.dart` |
| **Dependensi** | Tahap 0; sebaiknya Tahap 1 selesai agar status sesi tidak mengaburkan hasil |
| **BE dibutuhkan** | Putuskan kebijakan kesegaran (TTL) dan kontrak saat upstream gagal — `alert: null` **berbeda** dari tidak tersedia |
| **FE dibutuhkan** | Pakai `alerts/latest` dari backend; hentikan kartu gempa statis; hapus atau beri label `fallbackPadang` |
| **Migrasi** | Tidak ada |
| **Security** | SEC-01 (klaim SOS) **blocker rilis**; TD-14 (gempa fiktif) |
| **Kasus uji** | Alert ada/tidak ada/upstream gagal/timeout; format tanggal; relevansi wilayah; perilaku offline |
| **Acceptance** | (a) Tidak ada gempa fiktif tampil sebagai aktual; (b) "tidak ada alert" ≠ "gagal memuat"; (c) tidak ada teks "SOS terkirim", "petugas sedang mengarahkan", atau "SMS darurat" tanpa mekanisme nyata |
| **Risiko & mitigasi** | Keputusan produk SOS belum ada → tandai `Blocked`, jangan bangun endpoint spekulatif |
| **Complexity** | Tinggi (keputusan produk + UI) · **~5 hari** |

---

## Tahap 3 — Vision, verifikasi petugas, peta, evakuasi · P1

| Item | Isi |
|---|---|
| **Tujuan** | Alur laporan kerusakan terbukti end-to-end dari Flutter, termasuk verifikasi dan agregasi |
| **Modul** | `damage_assessment`, `map`, layar Vision/Peta/Evakuasi |
| **Endpoint** | #24–29, #46, #47, #48 |
| **FE terdampak** | `damage_report_repository.dart`, `damage_history_screen.dart`, `map_layer_repository.dart`, `peta_screen.dart`, `evacuation_location_service.dart`, `evacuation_guide_screen.dart` |
| **Dependensi** | Tahap 1 (sesi), Tahap 0 (fixture) |
| **BE dibutuhkan** | Konfirmasi agregasi heatmap hanya memakai laporan terverifikasi; tinjauan konkurensi verifikasi |
| **FE dibutuhkan** | Pisahkan "kosong" vs "gagal" (TD-05); jangan biarkan `mergeWithDefaults` menutupi kondisi server kosong (TD-06) |
| **Migrasi** | **Hanya jika** analisis constraint membuktikan perlu. Tidak ada migrasi spekulatif |
| **Security** | Sinkronisasi offline vs pertukaran akun (data akun A tidak bocor ke akun B); throttle laporan; validasi bbox |
| **Kasus uji** | Kirim laporan dari Flutter; retry idempoten; dua akun berbeda; offline lalu online; verify petugas; heatmap sebelum/sesudah; shelter server vs fallback |
| **Acceptance** | Laporan dibuat dari UI → tetap ada saat offline → sinkron tanpa duplikat → akun lain tidak melihatnya → petugas verifikasi → heatmap berubah → sumber shelter dapat dibedakan |
| **Risiko & mitigasi** | Regresi mapper offline lokal → backup fixture; classifier simulasi disalahpahami sebagai AI nyata → label dipertahankan |
| **Complexity** | Tinggi · **~6 hari** |
| **DoD** | Skenario terbukti dengan bukti UI + status HTTP tersanitasi; regression auth/alerts tidak rusak |

---

## Tahap 4 — Keluarga · P1

| Item | Isi |
|---|---|
| **Tujuan** | Fitur keluarga berhenti memakai data mock; persetujuan, status, dan administrasi grup tervalidasi |
| **Modul** | `family`, layar Keluarga |
| **Endpoint** | #30–42 |
| **FE terdampak** | `keluarga_screen.dart`, `family_assistance_screen.dart` |
| **Dependensi** | Tahap 1 (multi-akun) |
| **BE dibutuhkan** | Tinjauan atomicity approve/transfer/leave (TD-08). Repository tambahan **hanya bila** terbukti perlu |
| **FE dibutuhkan** | Ganti seluruh data mock dengan state server; tangani pending/approved/rejected; optimistic UI hanya bila aman |
| **Migrasi** | Tidak ada, kecuali review constraint membuktikan perlu |
| **Security** | IDOR (grup milik orang lain), cross-role access, privasi lokasi pada status |
| **Kasus uji** | Buat grup; join; approve; reject; remove; transfer admin; leave; delete; submit status; nonanggota akses grup lain; dua anggota approve bersamaan |
| **Acceptance** | Alur penuh 3 akun; status dibaca ulang dari DB; nonanggota tidak memperoleh data; transfer tidak meninggalkan grup tanpa pengelola |
| **Risiko & mitigasi** | Aksi destruktif tanpa konfirmasi → UX konfirmasi wajib; race → uji paralel di PostgreSQL |
| **Complexity** | Tinggi · **~7 hari** |
| **DoD** | Semua kasus uji hijau; tidak ada critical/high terbuka; dokumentasi endpoint keluarga diperbarui |


---

## Tahap 5 — Konten, profil, preferensi, perangkat · P1–P2

| Item | Isi |
|---|---|
| **Tujuan** | Informasi publik datang dari server, bukan hardcoded |
| **Modul** | `guides`, `common`, `news`, `accounts` (profil/preferensi/perangkat), Peta nearby |
| **Endpoint** | #11, #12, #13, #14, #15, #22, #23, #43, #44, #45, #53, #54 |
| **FE terdampak** | `home_screen.dart` (kontak, cuaca), `profile_screen.dart`, `pengaturan_screen.dart`, `buku_saku_sheet.dart` |
| **Dependensi** | Tahap 1 (profil/preferensi), Tahap 0 (fixture) |
| **BE dibutuhkan** | Perbaiki status 400 pada `UploadPhotoView` (`BE-C1`) |
| **FE dibutuhkan** | Pakai `emergency-contacts`, `guides`, `dashboard`/`news`; hapus hardcoded; pesan sukses hanya setelah respons sukses |
| **Migrasi** | Tidak ada |
| **Security** | Validasi upload (MIME, ukuran); masa berlaku konten darurat; data belum terverifikasi tidak tampil resmi |
| **Kasus uji** | Kontak, panduan, berita, kutipan dashboard; PATCH profil; preferensi; upload foto besar/tipe salah; posisi kosong |
| **Acceptance** | Perubahan profil tersimpan setelah login ulang; daftar kosong ≠ gagal; tidak ada UI mengklaim tersimpan tanpa respons sukses |
| **Risiko & mitigasi** | Konten seed belum terverifikasi tampil resmi → fixture sintetis + status verifikasi |
| **Complexity** | Sedang · **~5 hari** |
| **DoD** | Tidak ada hardcoded di layar produksi; regression keluarga/vision hijau |

---

## Tahap 6 — Staging & kesiapan rilis · P2 (optimasi P3)

| Item | Isi |
|---|---|
| **Tujuan** | Rilis dengan bukti QA lengkap dan jalur rollback |
| **Modul** | Deploy, observability |
| **Endpoint** | Seluruh (smoke) |
| **FE terdampak** | Konfigurasi base URL per environment |
| **Dependensi** | Tahap 1–5 |
| **BE dibutuhkan** | Perbaiki penyebab 500 Vercel (kandidat: env, migrasi, requirements) |
| **FE dibutuhkan** | Build terverifikasi Android + web; variabel API per environment |
| **Migrasi** | Lewat prosedur staging dulu; tidak ada destructive migration |
| **Security** | HSTS produksi, secret rotation, dependency audit, rate limit endpoint sensitif |
| **Kasus uji** | Regression penuh; perangkat fisik (kamera, BLE, izin, mode pesawat); rollback |
| **Acceptance** | Semua checklist `QA_STRATEGY.md` terisi; tidak ada critical/high terbuka; rollback terdokumentasi |
| **Risiko & mitigasi** | Produksi dipakai untuk seed/destructive test → staging terisolasi; serverless free tier mematikan proses → desain idempoten |
| **Complexity** | Sedang · **~5 hari** |
| **DoD** | Rilis disetujui pemilik modul + QA |

---

## Ringkasan komitmen

| Tahap | Prioritas | Estimasi | Penyangga |
|---|---|---:|---|
| 0 Baseline | P0 | 2 hari | — |
| 1 Auth | P0 | 4 hari | Tahap 0 |
| 2 Darurat | P0 | 5 hari | Tahap 0–1 |
| 3 Vision + Peta | P1 | 6 hari | Tahap 1 |
| 4 Keluarga | P1 | 7 hari | Tahap 1 |
| 5 Konten | P1–P2 | 5 hari | Tahap 1 |
| 6 Staging | P2 | 5 hari | Tahap 1–5 |
| **Total** | — | **~34 hari** | — |

Angka mengasumsikan satu engineer penuh waktu dan tanpa temuan baru yang mengubah ruang
lingkup. Temuan keamanan baru dapat menambah estimasi.

## Keputusan yang menunggu pemilik produk

| Keputusan | Dampak |
|---|---|
| SOS: dispatch nyata atau suar lokal saja? | Menentukan backend baru dibangun atau UI diubah |
| Konsumen operasi `officer/*` | Menentukan masuk aplikasi atau panel terpisah |
| Konsumen operasi `editor/*` | Bisa cukup Django Admin |
| Siapa berwenang memverifikasi kontak & shelter operasional? | Menentukan sumber data resmi dan fixture uji |

Selama keputusan di atas belum ada, operasi terkait tetap `Blocked` — dokumentasi dan
perbaikan auth **tidak** perlu menunggu.

| **DoD** | Skenario offline/upstream-gagal terbukti; tidak ada klaim keselamatan tanpa dasar; regression auth hijau |
