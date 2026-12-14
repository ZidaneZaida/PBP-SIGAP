# QA_STRATEGY — SIGAP

**Status:** wajib, gate untuk setiap modul
**Rujukan:** `PROJECT_AUDIT.md`, `API_INTEGRATION_MATRIX.md`, `INTEGRATION_ROADMAP.md`

QA adalah **mandatory gate**. Modul tidak boleh dinyatakan selesai hanya karena kode selesai.

---

## 1. Lingkungan uji

| Lingkungan | Database | Kegunaan | Aturan |
|---|---|---|---|
| **Unit/Test** | DB test Django | Unit, integration, API test | Tidak menyentuh DB dev/produksi |
| **Dev lokal** | PostgreSQL lokal (port terpisah) | Menjalankan app, uji manual | Fixture sintetis saja |
| **Staging** | PostgreSQL terisolasi | E2E, security test, uji perangkat | **Satu-satunya** tempat uji berisiko |
| **Produksi** | PostgreSQL produksi | Hanya smoke read-only | Dilarang seed, uji destruktif, uji ofensif |

**Larangan keras:** menjalankan `SMOKE_FULL=1`, seed, migration, atau uji keamanan terhadap
database produksi. Smoke produksi hanya endpoint `GET` publik.

---

## 2. Identitas & fixture

Fixture **sintetis**, dibuat lewat factory/management command khusus test:

| Alias | Role | Kegunaan |
|---|---|---|
| `qa_citizen_a` | citizen | Pemilik data; pembuat laporan/grup |
| `qa_citizen_b` | citizen | Uji isolasi antar-pengguna |
| `qa_officer` | officer | Verifikasi, operasi petugas |
| `qa_editor` | editor | Operasi editorial |
| `qa_nonmember` | citizen | Uji IDOR / cross-scope |

**Aturan data:**

- Jangan memverifikasi (`is_verified=True`) data kontak/shelter **nyata** hanya agar UI terisi.
- Data uji diberi prefiks `qa_` agar mudah dibersihkan.
- Bersihkan setelah run; jangan bercampur dengan data dev manual.

---

## 3. Testing levels

### 3.1 Unit test

Business logic, service, utility, validator, aturan otorisasi, penanganan error. Tidak memakai
network dan tidak bergantung urutan test.

### 3.2 Integration test (backend)

View + DB + middleware + permission + serializer. Relasi antarentitas, transaksi, rollback saat
error, bentuk request dan response (amplop, pagination, kode error).

### 3.3 API test

Wajib per endpoint:

- Permintaan valid
- Field wajib hilang
- Tipe data salah
- Nilai batas (min/max/kosong/panjang berlebih)
- Duplikat
- Resource tidak ada
- 401 tanpa token / token kedaluwarsa
- 403 role salah / objek milik orang lain
- 429 saat throttle aktif
- 500 disimulasikan hanya di unit test (mock), bukan produksi

Tandai `N/A` **dengan alasan** bila tidak relevan.

### 3.4 Frontend–backend integration test

- Endpoint yang dipanggil **tercatat** (bukan hanya "tidak ada error").
- Payload sesuai kontrak; response dapat diparse.
- Token terkirim; role menentukan akses.
- Loading, error, empty, offline, unauthorized ditangani.
- Data yang tampil **berasal dari** response, bukan state lokal.
- CRUD berjalan sesuai kebutuhan.
- Tidak ada mock data di alur produksi tanpa alasan terdokumentasi.

### 3.5 End-to-end test

Alur bisnis penuh dari sisi pengguna, mis.:
login → buka fitur → ambil data → ubah → simpan → **baca ulang** → hasil konsisten.

Daftar E2E minimum ada di §6.

### 3.6 Frontend test (Flutter)

- `flutter test`: parser model, repository, widget.
- `integration_test`: E2E pada perangkat/emulator (**belum ada saat ini** — TD-13).
- `flutter analyze` bersih (lint `info` wajib nol sesuai standar dokumen lama).

### 3.7 Regression test

Setelah setiap modul: jalankan seluruh test backend & Flutter, periksa modul dependen, dan

---

## 4. Security testing

Dilakukan **hanya** di staging.

| Skenario | Harapan |
|---|---|
| Authentication bypass | 401, tidak ada data terkirim |
| Token kedaluwarsa / diblacklist | 401; app melakukan logout atau refresh |
| Authorization bypass (role escalation) | 403 |
| Cross-role access (`citizen` → `officer/*`) | 403 |
| IDOR (ID grup/laporan milik orang lain) | 403/404, bukan data |
| Input manipulation (field tak dikenal) | diabaikan/validasi error; tidak mass-assign |
| SQL injection (string di parameter filter) | query tidak rusak, tidak bocor data |
| Sensitive data exposure | tidak ada token/password/koordinat presisi di respons publik |
| Rate limiting | 429 setelah ambang; tidak melumpuhkan user normal |
| Token invalidation | logout → refresh token tidak bisa dipakai |
| Upload abuse | tipe/ukuran salah ditolak aman |
| Error handling | tidak ada traceback/path/SQL di respons |

Hasil wajib dicatat dengan severity dan bukti. **Jangan menonaktifkan middleware/permission
agar test lulus.**

---

## 5. Bukti & pelaporan

Setiap modul menyertakan:

1. Daftar test yang dijalankan dan hasil (jumlah lulus/gagal).
2. Bukti UI untuk setiap acceptance criterion (screenshot/rekaman).
3. Request-response **tersanitasi** (token dihapus) untuk endpoint kritikal.
4. Identitas fixture yang dipakai.
5. Environment: lokal/staging, commit hash, waktu.
6. Daftar bug dengan severity.

**Larangan:** melaporkan test sebagai "passed" bila belum benar-benar dijalankan.

| Severity | Arti | Efek pada gate |
|---|---|---|
| Critical | Data bocor, klaim keselamatan palsu, kehilangan data | Blokir rilis |
| High | Fitur inti gagal, otorisasi bocor | Blokir rilis |
| Medium | Fitur terganggu, ada workaround | Perlu rencana perbaikan |
| Low | Kosmetik/peningkatan | Tidak memblokir |

---

## 6. E2E minimum per modul

### Auth
1. Register dari UI → login → tutup app → buka app tetap login
2. Paksa token kedaluwarsa → refresh atau logout bersih
3. Logout → login akun B → tidak ada data akun A
4. Password salah → 401, pesan tidak membocorkan detail

### Alerts / BMKG
1. Alert tersedia → tampil dengan sumber + waktu jelas
2. Tidak ada alert → "tidak ada peringatan", **bukan** error
3. Upstream gagal/timeout → status "tidak diketahui", **bukan** "aman", **bukan** gempa fiktif
4. Offline → konsisten dengan (3)

### Vision
1. Kirim laporan dari UI → muncul di riwayat
2. Offline → laporan lokal tersimpan
3. Online → sinkron tanpa duplikat (retry dua kali)
4. Akun B tidak melihat laporan akun A
5. Officer verifikasi → heatmap berubah → akun A melihat status terverifikasi
6. Sumber shelter server vs fallback dapat dibedakan

### Family
1. A buat grup → B join → A approve → B terlihat sebagai anggota
2. B submit status → A melihat status terbaca dari server
3. A transfer admin ke B → B mengelola, A tidak
4. B leave → grup tetap punya pengelola
5. Nonanggota tidak dapat mengakses grup

### Konten / Profil
1. Ubah profil → simpan → login ulang → perubahan tetap ada
2. Upload foto valid / tipe salah / ukuran berlebih
3. Kontak & panduan berasal dari server; kosong tampil kosong
4. Tidak ada UI mengklaim "berhasil" tanpa respons sukses

---

## 7. Matriks per operasi API

Setiap operasi di `API_INTEGRATION_MATRIX.md` harus punya baris cakupan:

| Kolom | Isi |
|---|---|
| Operasi | `#<n> METHOD path` |
| Kasus | valid / required-missing / wrong-type / boundary / duplicate / not-found / 401 / 403 / 429 |
| File test | path test |
| Hasil | lulus / gagal / `N/A` + alasan |
| Tanggal & commit | — |

---

## 8. Acceptance gate

Status: `Not Started` · `In Progress` · `Implemented` · `QA Failed` · `QA Passed` · `Blocked` · `Completed`

Modul hanya `Completed` bila **semua** terpenuhi:

- [ ] Seluruh endpoint terkait terintegrasi
- [ ] API contract sesuai (dokumen + test)
- [ ] Unit test lulus
- [ ] Integration test lulus
- [ ] API test lulus
- [ ] Frontend integration test lulus
- [ ] E2E modul lulus
- [ ] Security check relevan lulus
- [ ] Regression test lulus
- [ ] Tidak ada bug Critical/High terbuka
- [ ] Dokumentasi diperbarui
- [ ] Acceptance criteria terpenuhi

`Implemented` ≠ `QA Passed`. `QA Passed` ≠ `Completed` (butuh persetujuan).

### Alur ketika bug ditemukan

1. Dokumentasikan bug (reproduksi, dampak, severity)
2. Identifikasi root cause
3. Perbaiki
4. Jalankan ulang test terkait
5. Jalankan regression relevan
6. Baru nyatakan `QA Passed` bila seluruh kriteria terpenuhi

---

## 9. Tooling

| Kebutuhan | Tool | Status |
|---|---|---|
| Unit/integration/API backend | `manage.py test` + DRF `APIClient` | tersedia |
| Lint backend | `ruff check` | tersedia |
| Test Flutter | `flutter test` | tersedia (7 file) |
| Lint Flutter | `flutter analyze` | tersedia |
| E2E Flutter | `integration_test` | **belum ada** (TD-13) |
| Smoke HTTP | `scripts/smoke_online.sh` (read-only default) | tersedia |
| Koleksi API manual | `curl` terdokumentasi | sebagian |
| Audit dependency | `pip-audit` / Dependabot | **belum ada** (SEC-12) |
| Perangkat fisik | Android, BLE, kamera | wajib untuk modul terkait |
| Uji konkurensi | dua proses/thread terhadap PostgreSQL | **belum ada** |

---

## 10. Aturan operasional

1. Jangan menonaktifkan validasi/middleware/auth agar test lulus.
2. Jangan menyembunyikan kegagalan test.
3. Jangan mengubah konfigurasi produksi.
4. Jangan melakukan operasi database destruktif tanpa persetujuan.
5. Gunakan environment dev/test untuk validasi.
6. Setiap perubahan memiliki alasan teknis jelas.
7. Update dokumentasi dan progress setelah setiap modul.
8. Jika menemukan masalah arsitektur/security kritis, dokumentasikan dan prioritaskan.
9. Jika requirement ambigu, minta klarifikasi — jangan mengasumsikan business logic.

pastikan tidak ada breaking change tak disengaja pada kontrak.
