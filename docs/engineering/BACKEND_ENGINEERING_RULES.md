# BACKEND_ENGINEERING_RULES — SIGAP

**Status:** permanen, berlaku selama pengerjaan proyek
**Stack:** Django 5.2 · DRF 3.16 · PostgreSQL · SimpleJWT
**Rujukan audit:** `PROJECT_AUDIT.md`

Aturan ini menetapkan standar minimum. Penyimpangan harus dicatat dengan alasan teknis tertulis.

---

## 1. Clean code & maintainability

### 1.1 Wajib

- **Single Responsibility.** Satu view = satu tanggung jawab HTTP. Aturan bisnis lintas-entitas
  pindah ke service (`apps/<domain>/services.py`).
- **Separation of Concerns.** HTTP (view) / validasi I-O (serializer) / aturan bisnis (service) /
  akses data (ORM manager bila perlu) / error (exception handler bersama).
- **DRY.** Amplop respons, pagination, audit log dipakai bersama — jangan salin.
- **KISS.** Solusi paling sederhana yang benar. Tidak ada abstraksi dengan satu implementasi.
- **Naming.** `snake_case` (Python), `PascalCase` (class), konstanta di `settings`/`constants`.
  View: `<Domain><Action>View`. Service: `<Verb><Noun>Service`.
- **Modular.** Satu app Django per domain. Tidak ada dependency silang kecuali lewat service publik.
- **Explicit error handling.** Tidak ada `except Exception: pass`. Tangkap tipe spesifik, catat log.
- **Readable.** Docstring untuk fungsi non-trivial.

### 1.2 Dilarang

- Business logic di router atau URL conf.
- Fat controller tanpa pemecahan.
- Duplikasi business logic antardomain.
- Hardcoded credential, secret, URL internal, atau ID lingkungan.
- Refactoring di luar scope tanpa analisis dampak dan persetujuan.
- Mengubah arsitektur menyeluruh tanpa alasan teknis tertulis.

### 1.3 Utang teknis terdaftar

`apps/family/views.py` mengandung transaksi lintas-entitas langsung di view (TD-07). Bila
menyentuh file ini, pecah ke service **hanya** untuk bagian yang disentuh — jangan refactor
global sekaligus.

---

## 2. API design & kontrak

### 2.1 Method & status code

| Keperluan | Method | Status |
|---|---|---|
| Baca koleksi/detail | GET | 200 |
| Buat | POST | 201 |
| Ubah sebagian | PATCH | 200 |
| Hapus | DELETE | 200 (dengan pesan) atau 204 |
| Validasi gagal | — | 400 |
| Belum auth | — | 401 |
| Terautentikasi tapi tidak berhak | — | 403 (termasuk resource milik orang lain; `404` hanya bila sengaja anti-enumerasi dan didokumentasikan) |
| Endpoint tidak ada | — | 404 |
| Duplikat/konflik state | — | 409 |
| Rate limit | — | 429 |
| Server error | — | 500 tanpa detail internal |

### 2.2 Bentuk respons (tidak boleh berubah tanpa kesepakatan)

- Sukses: `{"status": "success", "data": {...}}`
- Paginasi: `{"status": "success", "count", "next", "previous", "results": [...]}` — `results`
  di **level atas**
- Error: `{"status": "error", "code", "message", "errors"?}`

**Aturan mutlak:** respons sukses **wajib** memakai helper sukses dengan status 2xx; dilarang
memakai helper sukses dengan `status_code` 4xx/5xx. Kasus `UploadPhotoView` (`BE-C1`) adalah
pelanggaran dan menjadi contoh yang dilarang.

### 2.3 Validasi

- Semua input divalidasi di serializer backend. **Validasi client tidak dihitung.**
- Gunakan allowlist field; dilarang `**request.data` langsung ke model.
- Validasi tipe, rentang, panjang, enum, format tanggal, dan kepemilikan referensi.

### 2.4 Dokumentasi & breaking changes

- Setiap endpoint terdaftar di `docs/api-documentation.md` (method, path, auth, request,
  response, status error).
- Perubahan nama field/format respons = **breaking change**. Wajib: analisis konsumen, catatan
  di dokumen, dan strategi kompatibilitas sebelum merge.

### 2.5 Pagination, filter, sort

- Gunakan `ApiPageNumberPagination` bersama. `max_page_size = 30` tidak diubah tanpa alasan.
- Filter ditulis eksplisit dengan allowlist parameter.
- Default ordering **wajib** ditetapkan agar hasil deterministik.

---

## 3. Database & data integrity

### 3.1 Wajib

- **Referential integrity.** `on_delete` dipilih sadar: `PROTECT` untuk data rujukan penting,
  `CASCADE` hanya bila anak tidak bermakna tanpa induk.
- **Unique constraint** di level DB untuk aturan unik (contoh benar: `DamageReport`,
  `FamilyMembership`, `Alert`).
- **Index** untuk kolom yang difilter/diurutkan pada jalur baca utama. Tambah setelah terbukti perlu.
- **Transaksi** (`transaction.atomic()`) untuk operasi multi-tabel yang harus atomik.
- **Tipe data konsisten.** Koordinat, skor, timestamp memakai tipe sama di semua model.
- **Migrasi aman.** Tambah kolom nullable → isi → batasi. Dilarang `DROP`/`ALTER` destruktif
  tanpa persetujuan pemilik data.
- **N+1 dicegah** dengan `select_related` / `prefetch_related`.
- **Race condition** dianalisis; pakai `select_for_update` hanya di dalam `atomic()`.

### 3.2 Dilarang

- Menghapus/mengubah data produksi tanpa prosedur tertulis dan persetujuan.
- Destructive migration tanpa approval.
- Mengandalkan validasi frontend untuk menjaga integritas.
- Transaksi berlebihan untuk satu `save()` biasa.
- Menambah cache/retry/konkurensi tanpa memahami konsistensi data.

### 3.3 Utang teknis terdaftar

`select_for_update` belum dipakai (TD-08). Operasi transisi keanggotaan keluarga dan verifikasi

---

## 4. Authentication & authorization

- Autentikasi (siapa) dipisah dari otorisasi (boleh apa). Dua-duanya **wajib** di backend.
- Default = tertutup. Endpoint publik harus eksplisit `AllowAny` **dan** tercatat di dokumen.
- **RBAC** lewat `permission_classes` (`IsAuthenticated`, `IsOfficer`, `IsEditor`).
- **Ownership** diperiksa per objek: `queryset.filter(user=request.user)`. Jangan ambil objek
  dulu lalu memeriksa `if obj.user_id == request.user.id` tanpa filter di query.
- **Cegah IDOR**: ID di URL (grup, laporan, titik) wajib divalidasi kepemilikannya.
- **Least privilege**: role tidak dipercaya dari client; token diverifikasi per request.
- Token: access 60 menit, refresh rotate + blacklist (sudah aktif). Jangan diperpanjang tanpa
  alasan keamanan tertulis.

---

## 5. Security engineering

| Area | Aturan |
|---|---|
| OWASP Top 10 / API Top 10 | Rujukan default saat review |
| Input validation | Server-side, allowlist, batas ukuran payload |
| SQL Injection | Hanya ORM berparameter; raw SQL butuh persetujuan + parameterisasi |
| XSS | Respons JSON; tidak ada HTML render tanpa escaping |
| CSRF | JWT header tidak butuh CSRF; **jika** ada konsumen cookie/session, CSRF wajib diaktifkan |
| CORS | Allowlist origin; `CORS_ALLOW_ALL_ORIGINS=False` tidak boleh diubah |
| Rate limiting | Endpoint tulis & sensitif wajib punya scope throttle. `officer/*` dan `editor/*` perlu scope terpisah (SEC-09) |
| Password | Argon2 + validator; tidak pernah di-log; tidak dikembalikan di respons |
| Token | Tidak di-log; tidak di URL query; transport HTTPS |
| Secret & env | Lewat env; `.env` tidak di-commit; `SECRET_KEY` acak ≥ 50 karakter |
| Data sensitif | Tidak ada koordinat presisi, nomor HP anggota keluarga, atau foto di respons publik |
| Upload | Allowlist MIME, batas ukuran, nama file tidak dipercaya, akses terkontrol |
| Audit | Aksi sensitif (verifikasi, hapus, transfer admin, perubahan data resmi) masuk `AuditLog` |
| Mass assignment | Serializer eksplisit `fields`; dilarang `exclude = []` |
| Broken access control | Uji lintas-role **wajib** punya test case |
| Secure error | Tidak ada traceback/SQL/path di respons; gunakan amplop error |
| Dependency | Audit kerentanan berkala; pin versi via `requirements.txt` |

**Peringatan:** memakai JWT, HTTPS, atau DRF **bukan** bukti aplikasi aman. Setiap endpoint
dinilai dari threat model-nya sendiri.

---

## 6. Performance & reliability

- Query efisien; ukur sebelum optimasi. Jika menambah index, sertakan alasan.
- **Timeout eksplisit** pada panggilan eksternal (BMKG `timeout=6` sudah benar).
- **Connection pooling** via `CONN_MAX_AGE` + `CONN_HEALTH_CHECKS` — jangan menaikkan tanpa pengukuran.
- **Retry** hanya untuk operasi idempoten, dengan backoff terbatas.
- **Idempotency** untuk buat-laporan: kunci klien unik (`client_report_id` sudah benar).
- **Graceful degradation.** Kegagalan upstream ≠ data kosong ≠ aman. Bedakan ketiganya.
- Caching punya TTL dan strategi invalidasi eksplisit (`heatmap` 30 detik sudah benar).
- Logging: level tepat, tanpa data sensitif, sertakan request ID bila tersedia.

---

## 7. Definition of Done (setiap perubahan backend)

- [ ] Tidak ada perubahan kontrak tanpa dokumentasi
- [ ] Validasi di serializer, bukan manual di view
- [ ] Authorization diperiksa, termasuk kasus objek milik orang lain
- [ ] Constraint/transaksi dipertimbangkan dan didokumentasikan
- [ ] Tidak ada secret/hardcode baru
- [ ] Unit + integration + API test untuk perubahan ini lulus
- [ ] Regression modul terdampak dijalankan
- [ ] `ruff check` bersih
- [ ] `docs/api-documentation.md` diperbarui bila kontrak berubah
- [ ] `IMPLEMENTATION_PROGRESS.md` diperbarui

laporan wajib **dianalisis** sebelum dinyatakan selesai.
