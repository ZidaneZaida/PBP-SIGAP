# PROJECT_AUDIT — SIGAP (Siaga Bencana Kota Padang)

**Tanggal audit:** 4 Desember 2026
**Commit yang diaudit:** `6dc8491c36f733d57667f22d6f4cf5e1dfef58f8` (`feat/impbe`)
**Metode:** pemeriksaan statis (baca source, AST untuk enumerasi `urlpatterns`, grep pemanggil).
**Batasan:** dokumen ini **tidak** menyatakan ada modul lulus QA. Seluruh modul berstatus
`Not Started` kecuali disebutkan bukti runtime eksplisit di §9.

> Audit adalah **baseline**. Tidak ada source code yang diubah, tidak ada migrasi dijalankan,
> tidak ada konfigurasi produksi yang disentuh.

---

## 1. Snapshot kondisi repository

| Item | Nilai |
|---|---|
| Branch | `feat/impbe` (maju 3 commit dari `main`) |
| Working tree | `M backend/scripts/smoke_online.sh` (1 baris, ada **sebelum** audit) |
| Frontend | Flutter 3.47.8 / Dart 3.13.7, 52 file Dart di `app/lib` |
| Backend | Python 3.13, Django 5.2, DRF 3.16, PostgreSQL (psycopg 3) |
| Test FE | 7 file di `app/test` (66 test laporan lama — belum dijalankan ulang) |
| Test BE | 48 test laporan lama (belum dijalankan ulang pada audit ini) |
| CI | `.github/workflows` **tidak ada** (disebut README, tidak terwujud) |

### 1.1 Struktur

```
PBP-SIGAP/
├── app/        Flutter (Android, Web, Linux, macOS, Windows, iOS)
├── backend/    Django + DRF
│   ├── config/         settings, urls
│   ├── apps/           accounts, alerts, common, damage_assessment,
│   │                   family, guides, map, news, notifications
│   ├── api/index.py    entry point @vercel/python
│   └── scripts/        prepare_online_db.sh, smoke_online.sh
└── docs/       dokumentasi produk & teknis
```

---

## 2. Backend audit

### 2.1 Arsitektur & dependency

| Aspek | Implementasi |
|---|---|
| Framework | Django 5.2, DRF 3.16 |
| ORM | Django ORM (tidak ada raw SQL ditemukan) |
| Database | PostgreSQL via `psycopg[binary]` 3.2; fallback SQLite di `config/settings.py:108` |
| Auth | `djangorestframework-simplejwt` 5.5 (`JWTAuthentication`) |
| CORS | `django-cors-headers` 4.7, `CORS_ALLOW_ALL_ORIGINS = False` |
| Env | `django-environ` + `dj-database-url` |
| Hashing | `argon2-cffi` (`PASSWORD_HASHERS`, `settings.py:177`) |
| Storage | `whitenoise` (static), Supabase (foto, opsional) |
| Notifikasi | `firebase-admin` 6.6 (aman bila kredensial kosong) |
| Deploy | Vercel (`vercel.json`, `api/index.py`), gunicorn tersedia |

**Modularitas:** satu app Django per domain. View menangani HTTP + orkestrasi; serializer
menangani validasi; sebagian view memuat business logic langsung (lihat §6 TD-07).

### 2.2 Modul & domain

| App | Tanggung jawab | Model utama |
|---|---|---|
| `accounts` | Pengguna, profil, preferensi, token perangkat, auth | `User`, `UserProfile`, `DeviceToken` |
| `alerts` | Peringatan bencana + ingest BMKG | `Source`, `Alert` |
| `common` | Amplop respons, pagination, exception handler, geo, audit, health, dashboard, seed | `AuditLog` |
| `damage_assessment` | SIGAP-Vision: laporan, heatmap, verifikasi petugas | `DamageReport` |
| `family` | Grup keluarga, persetujuan keanggotaan, status keselamatan | `FamilyGroup`, `FamilyMembership`, `SafetyStatus` |
| `guides` | Kontak darurat, panduan kebencanaan | `EmergencyContact`, `Guide` |
| `map` | Titik bantuan, zona risiko (GeoJSON), nearby haversine | `AssistancePoint`, `RiskZone` |
| `news` | Berita + alur editorial | `NewsArticle` |
| `notifications` | Pengiriman FCM (bukan app ber-`urls`) | — |


### 2.3 Middleware (`backend/config/settings.py:55`)

`SecurityMiddleware` → `WhiteNoiseMiddleware` → `CorsMiddleware` → `SessionMiddleware` →
`CommonMiddleware` → `CsrfViewMiddleware` → `AuthenticationMiddleware` → `MessageMiddleware` →
`XFrameOptionsMiddleware`.

**Catatan:** API berbasis JWT (header `Authorization`) tidak membutuhkan CSRF untuk konsumen
mobile. Aktifnya `CsrfViewMiddleware` **tidak** berarti API kebal CSRF: bila kelak ada konsumen
berbasis cookie/session, CSRF harus dikaji ulang.

### 2.4 Konfigurasi keamanan yang sudah ada

| Kontrol | Status | Lokasi |
|---|---|---|
| `AUTH_PASSWORD_VALIDATORS` | ✅ aktif | `:167` |
| Argon2 password hasher | ✅ | `:177` |
| Access token 60 menit (env) | ✅ | `:211` |
| Refresh token 7 hari (env) | ✅ | `:214` |
| `ROTATE_REFRESH_TOKENS = True` | ✅ | `:217` |
| `BLACKLIST_AFTER_ROTATION = True` | ✅ | `:218` |
| `CORS_ALLOW_ALL_ORIGINS = False` | ✅ | `:257` |
| `SECURE_SSL_REDIRECT` (aktif saat `DEBUG=False`) | ✅ | `:268` |
| `SECURE_PROXY_SSL_HEADER` | ✅ | `:265` |
| `CSRF_COOKIE_SECURE` | ✅ | `:270` |
| Throttle default anon `120/min` | ✅ | `:196` |
| Throttle `damage_report` per-endpoint | ✅ | deklarasi di view |
| `REQUIRE_DATABASE_URL` guard | ✅ | `:115` |
| Logging | ✅ dasar | `:314` |
| `SECURE_HSTS_SECONDS = 0` | ⚠️ sengaja (free tier) | `:271` |
| `SECURE_HSTS_INCLUDE_SUBDOMAINS` / `PRELOAD` | ⚠️ tidak diset | — |
| `SECURE_CONTENT_TYPE_NOSNIFF` | ⚠️ perlu konfirmasi eksplisit | — |
| Session cookie `HttpOnly` / `SameSite` | ⚠️ tidak eksplisit | — |

### 2.5 Kontrak respons

- **Sukses:** `{"status": "success", "data": <payload>, "message": <opsional>}`
- **Paginasi:** `{"status": "success", "count", "next", "previous", "results"}`
  — `results` di **level atas**, bukan di dalam `data` (`apps/common/pagination.py`).
- **Error:** `{"status": "error", "code", "message", "errors"?}` via
  `apps/common/exceptions.py:api_exception_handler`.

Kode error: `VALIDATION_ERROR`, `UNAUTHORIZED`, `FORBIDDEN`, `NOT_FOUND`,
`METHOD_NOT_ALLOWED`, `CONFLICT`, `RATE_LIMITED`. Handler 404/500 global di `config/urls.py`.

**Anomali kontrak:**

| ID | Lokasi | Masalah |
|---|---|---|
| BE-C1 | `apps/accounts/views.py:108` | `UploadPhotoView` mengembalikan `ok(..., status_code=400)` saat `photo` kosong — body sukses dengan HTTP 400. Melanggar amplop error. |
| BE-C2 | `apps/common/pagination.py` | Paginasi pakai `results` di level atas; `ApiClient` Flutter mengembalikan seluruh body bila ada `results` — **dua bentuk payload** di client. |
| BE-C3 | `apps/accounts/views.py:63` | `LogoutView` menerima `refresh` dari body; perilaku saat token sudah diblacklist belum terdokumentasi. |

### 2.6 Database — constraint & integritas

Constraint/indeks yang **terbukti ada di source**:

| Model | Constraint / Index |
|---|---|
| `accounts.User` | `Index(fields=["role"])` `idx_users_role` (`:60`) |
| `alerts.Alert` | `UniqueConstraint` (`:85`) + `indexes` (`:89`) |
| `common.AuditLog` | `indexes` (`:45`) |
| `damage_assessment.DamageReport` | `indexes` (`:87`) + `UniqueConstraint` (`:94`) |
| `family.FamilyMembership` | `UniqueConstraint` (`:88`) + `indexes` (`:92`) |
| `family.SafetyStatus` | `indexes` (`:138`) |
| `guides.EmergencyContact` | `Index(is_active, sort_order)` (`:41`) |
| `guides.Guide` | `Index(disaster_type, phase, sort_order)` (`:75`) |
| `map.AssistancePoint` | `indexes` (`:48`) |
| `map.RiskZone` | `Index(hazard_type)` (`:90`) |
| `news.NewsArticle` | `indexes` (`:43`) |

Transaksi eksplisit ditemukan di 3 tempat: `damage_assessment/views.py:74`,
`family/views.py:52`, `family/views.py:236`.

**Tidak ditemukan:** `select_for_update` di mana pun. Operasi yang mengubah keanggotaan
(approve/transfer admin) dan agregasi heatmap berpotensi race condition pada PostgreSQL.
**Perlu analisis, belum tentu perlu diubah.**

### 2.7 Kewajiban auth per endpoint

- `IsAuthenticated`: `me/*`, `damage-reports/*` (list/create, my)
- `IsAuthenticated + IsOfficer`: seluruh `officer/*`
- `AllowAny`: `health/`, `damage-reports/heatmap/`, `shelters/tsunami/`, `alerts/*`, `news/*`,
  `guides/*`, `map/risk-zones/`, `assistance-points/`


---

## 3. Frontend audit

### 3.1 Struktur & state management

- **Framework:** Flutter, arsitektur feature-first (`lib/features/<domain>/{data,domain,presentation}`).
- **State management:** `StatefulWidget` + `setState` per layar. **Tidak ada** Provider,
  Riverpod, Bloc, atau GetX. Tidak ada state store lintas-layar selain `TokenManager`
  (SharedPreferences) dan repository singleton.
- **Layer data:** `core/network/api_client.dart` (`http.Client` + parsing amplop),
  `api_config.dart` (konstanta path), `token_manager.dart`.
- Total file Dart: **52**.

### 3.2 Halaman & fitur (21 screen)

| Fitur | File |
|---|---|
| Splash | `splash/.../splash_screen.dart` |
| Auth | `auth/.../login_screen.dart`, `register_screen.dart` |
| Beranda / Dashboard | `dashboard/.../home_screen.dart`, `dashboard_screen.dart` |
| Peringatan | `alerts/.../peringatan_screen.dart`, `alerts_screen.dart` |
| Peta | `map/.../peta_screen.dart`, `risk_map_screen.dart` |
| Keluarga | `family/.../keluarga_screen.dart`, `family_assistance_screen.dart` |
| Evakuasi | `evacuation/.../evacuation_guide_screen.dart` |
| Suar SOS | `emergency/.../emergency_beacon_screen.dart` |
| Vision (6 layar) | `sigap_vision_screen`, `damage_camera_screen`, `damage_analysis_screen`, `damage_result_screen`, `damage_history_screen`, `damage_preview_screen` |
| Profil | `profile/.../profile_screen.dart` |
| Pengaturan | `settings/.../settings_screen.dart`, `pengaturan_screen.dart` |

### 3.3 Pemakaian `ApiClient` — hanya 5 file

```
lib/features/auth/data/auth_service.dart                       → register, login, logout, me
lib/features/vision/data/damage_report_repository.dart         → damage-reports, my/
lib/features/map/data/map_layer_repository.dart                → risk-zones, heatmap
lib/features/evacuation/data/evacuation_location_service.dart  → shelters/tsunami/
```

**Layar dengan nol referensi ke `ApiClient`, `Service`, atau `Repository`:**

| Layar | Bukti |
|---|---|
| `peringatan_screen.dart` | 0 match `Repository\|Service\|ApiClient\|fetch\|http` |
| `keluarga_screen.dart` | 0 match; `_familyMembers` hardcoded line 86 |
| `family_assistance_screen.dart` | 0 match; `_members` line 83, `_facilities` line 122 |
| `profile_screen.dart` | 0 match |
| `dashboard_screen.dart` | turunan `HomeScreen`; `home_screen.dart` 0 match |
| `pengaturan_screen.dart` | 0 match |

### 3.4 Auth flow & session

1. `LoginScreen:55` → `AuthService().login()` → `POST /api/auth/login/` →
   `TokenManager.saveTokens()` + `saveUserData()`.
2. `RegisterScreen:86` → `AuthService().register()` → `POST /api/auth/register/`.
3. `pengaturan_screen.dart:650` → `AuthService().logout()`.
4. Token disimpan di **`SharedPreferences`** (bukan secure storage).
5. `ApiClient` menyisipkan `Authorization: Bearer` bila `requiresAuth: true`.
6. **Tidak ada** pemanggilan `ApiConfig.refresh` / `auth/token/refresh/` di mana pun di app.
7. `AuthService.getProfile()` ada **tetapi tidak ditemukan pemanggil layar**.

**Konsekuensi:** access token kedaluwarsa (60 menit) → `401` → tidak ada refresh otomatis.

### 3.5 `UserModel` — cacat round-trip

- `fromJson()` membaca `profile.phone`, `profile.photo_url`, `profile.primary_area` (**bersarang**).
- `toJson()` menulis `phone`, `photo_url`, `primary_area` di **level atas**.
- `TokenManager.saveUserData(user.toJson())` dibaca kembali via `fromJson` → **field profil
  hilang setelah cache round-trip**.

### 3.6 Penanganan state

| State | Status |
|---|---|
| Loading | Ada lokal per layar (`setState` + `CircularProgressIndicator`) |
| Error | `ApiException` dengan `code`/`message`; sebagian repository **menelan error** lalu `[]` |
| Empty | Ada di beberapa layar; **tidak membedakan** "kosong" vs "gagal" |
| Unauthorized | Belum terverifikasi terpusat |
| Offline | Ada banner + fallback (Vision, Peta, Evakuasi) |


---

## 4. API inventory — 58 operasi

Format: `METHOD path`. Dihitung per method × pola URL. Sumber: AST atas `apps/*/urls.py`.

| # | Domain | Method | Path | View | Auth |
|---:|---|---|---|---|---|
| 1 | accounts | POST | `auth/register/` | `RegisterView` | AllowAny |
| 2 | accounts | POST | `auth/login/` | `LoginView` | AllowAny |
| 3 | accounts | POST | `auth/token/refresh/` | `RefreshView` | AllowAny |
| 4 | accounts | POST | `auth/logout/` | `LogoutView` | IsAuthenticated* |
| 5 | accounts | POST | `auth/password/reset/` | `PasswordResetRequestView` | AllowAny |
| 6 | accounts | POST | `auth/password/reset/confirm/` | `PasswordResetConfirmView` | AllowAny |
| 7 | accounts | POST | `auth/password/change/` | `PasswordChangeView` | IsAuthenticated |
| 8 | accounts | GET | `me/` | `MeView` | IsAuthenticated |
| 9 | accounts | PATCH | `me/` | `MeView` | IsAuthenticated |
| 10 | accounts | DELETE | `me/` | `MeView` | IsAuthenticated |
| 11 | accounts | POST | `me/upload-photo/` | `UploadPhotoView` | IsAuthenticated |
| 12 | accounts | GET | `me/preferences/` | `PreferencesView` | IsAuthenticated |
| 13 | accounts | PATCH | `me/preferences/` | `PreferencesView` | IsAuthenticated |
| 14 | accounts | POST | `me/device-token/` | `DeviceTokenView` | IsAuthenticated |
| 15 | accounts | DELETE | `me/device-token/` | `DeviceTokenView` | IsAuthenticated |
| 16 | alerts | GET | `alerts/` | `AlertListView` | AllowAny |
| 17 | alerts | GET | `alerts/latest/` | `AlertLatestView` | AllowAny |
| 18 | alerts | GET | `alerts/<uuid>/` | `AlertDetailView` | AllowAny |
| 19 | alerts | GET | `officer/alerts/` | `OfficerAlertListCreateView` | IsOfficer |
| 20 | alerts | POST | `officer/alerts/` | `OfficerAlertListCreateView` | IsOfficer |
| 21 | alerts | PATCH | `officer/alerts/<uuid>/` | `OfficerAlertDetailView` | IsOfficer |
| 22 | common | GET | `health/` | `HealthView` | AllowAny |
| 23 | common | GET | `dashboard/` | `DashboardView` | AllowAny |
| 24 | damage | GET | `damage-reports/` | `DamageReportListCreateView` | IsAuthenticated |
| 25 | damage | POST | `damage-reports/` | `DamageReportListCreateView` | IsAuthenticated |
| 26 | damage | GET | `damage-reports/my/` | `MyDamageReportsView` | IsAuthenticated |
| 27 | damage | GET | `damage-reports/heatmap/` | `DamageReportHeatmapView` | AllowAny |
| 28 | damage | GET | `officer/damage-reports/pending/` | `OfficerDamageReportPendingView` | IsOfficer |
| 29 | damage | PATCH | `officer/damage-reports/<uuid>/verify/` | `OfficerDamageReportVerifyView` | IsOfficer |
| 30 | family | POST | `family/groups/` | `CreateGroupView` | IsAuthenticated |
| 31 | family | GET | `family/my-groups/` | `MyGroupsView` | IsAuthenticated |
| 32 | family | POST | `family/join/` | `JoinGroupView` | IsAuthenticated |
| 33 | family | GET | `family/groups/<uuid>/members/` | `MembersView` | IsAuthenticated |
| 34 | family | GET | `family/groups/<uuid>/pending/` | `PendingView` | IsAuthenticated |
| 35 | family | POST | `family/groups/<uuid>/members/<uuid>/approve/` | `ApproveMemberView` | IsAuthenticated |
| 36 | family | POST | `family/groups/<uuid>/members/<uuid>/reject/` | `RejectMemberView` | IsAuthenticated |
| 37 | family | DELETE | `family/groups/<uuid>/members/<uuid>/` | `RemoveMemberView` | IsAuthenticated |
| 38 | family | POST | `family/groups/<uuid>/transfer-admin/` | `TransferAdminView` | IsAuthenticated |
| 39 | family | POST | `family/groups/<uuid>/status/` | `SubmitStatusView` | IsAuthenticated |
| 40 | family | POST | `family/groups/<uuid>/regenerate-invite/` | `RegenerateInviteView` | IsAuthenticated |
| 41 | family | DELETE | `family/groups/<uuid>/leave/` | `LeaveGroupView` | IsAuthenticated |
| 42 | family | DELETE | `family/groups/<uuid>/` | `DeleteGroupView` | IsAuthenticated |
| 43 | guides | GET | `emergency-contacts/` | `EmergencyContactListView` | AllowAny |
| 44 | guides | GET | `guides/` | `GuideListView` | AllowAny |
| 45 | map | GET | `map/nearby/` | `NearbyView` | AllowAny |
| 46 | map | GET | `map/risk-zones/` | `RiskZoneLayerView` | AllowAny |
| 47 | map | GET | `assistance-points/` | `AssistancePointListView` | AllowAny |
| 48 | map | GET | `shelters/tsunami/` | `TsunamiShelterListView` | AllowAny |
| 49 | map | POST | `officer/assistance-points/` | `OfficerAssistancePointView` | IsOfficer |
| 50 | map | PATCH | `officer/assistance-points/<uuid>/` | `OfficerAssistancePointDetailView` | IsOfficer |
| 51 | map | POST | `officer/risk-zones/` | `OfficerRiskZoneView` | IsOfficer |
| 52 | map | PATCH | `officer/risk-zones/<uuid>/` | `OfficerRiskZoneDetailView` | IsOfficer |
| 53 | news | GET | `news/` | `NewsListView` | AllowAny |
| 54 | news | GET | `news/<str:key>/` | `NewsDetailView` | AllowAny |
| 55 | news | GET | `editor/news/` | `EditorNewsListCreateView` | IsEditor |
| 56 | news | POST | `editor/news/` | `EditorNewsListCreateView` | IsEditor |
| 57 | news | PATCH | `editor/news/<uuid>/` | `EditorNewsDetailView` | IsEditor |
| 58 | news | DELETE | `editor/news/<uuid>/` | `EditorNewsDetailView` | IsEditor |

\* Kewajiban auth `LogoutView` tidak terbaca eksplisit dari source; perlu dicatat saat
menyusun matriks final.

**Rekap:** 58 operasi — **10** direferensikan client Flutter, **48** tanpa referensi client.
Dari 10 tersebut: 1 mismatch kontrak, 5 partial, dan 4 sisanya belum punya bukti.

**Penting:** 48 tanpa referensi **bukan** berarti 48 fitur wajib dibangun. Konsumen
(officer / editor / ops / admin) harus ditetapkan dulu — lihat `API_INTEGRATION_MATRIX.md`.


---

## 5. Integration gap analysis

Kategori: **I**ntegrated, **P**artially, **N**ot Integrated, **B**ackend Missing,
**C**ontract Mismatch, **U**nverified.

| Alur bisnis | Kategori | Bukti | Dampak |
|---|---|---|---|
| Registrasi akun | **C** | `register_screen.dart:86` mengirim `email`, `password`, `full_name`; `RegisterSerializer` (`serializers.py:19`) mewajibkan `password_confirm`. Smoke test mengirim field itu manual sehingga lulus. | **Registrasi lewat UI gagal validasi.** Cacat P0. |
| Login | **P** | Pemanggil ada; token disimpan; tanpa refresh otomatis | Sesi mati setelah 60 menit |
| Sesi & logout | **P** | Logout ada; token di `SharedPreferences`; tidak ada `refresh` call | Tidak ada perpanjangan sesi; risiko token plaintext |
| Profil | **N** | `getProfile()` ada di service **tanpa pemanggil layar**; `profile_screen.dart` 0 referensi; tombol "Profil berhasil disimpan!" (`:167`) tanpa save | Data tidak tersimpan meski UI mengklaim berhasil |
| Preferensi | **N** | `ApiConfig.preferences` ada, 0 pemakaian | Tidak tersimpan |
| Upload foto | **N** | `ApiConfig` tidak punya konstanta upload-photo; `profile_screen.dart` hanya snackbar (`:124`, `:146`) | Foto tidak terunggah; `BE-C1` menambah masalah kontrak |
| Perangkat / FCM | **N** | `device-token` 0 pemakaian | Notifikasi push tidak aktif |
| Peringatan / BMKG | **N** + **B** | `bmkg_service.dart:91` memanggil `autogempa.json` **langsung** (bypass backend); backend memakai `gempadirasakan.json`. `peringatan_screen.dart:595` kartu gempa **statis**. `alerts/` 0 pemakaian | Tab Peringatan menampilkan gempa fiktif; backend tidak diuji |
| Kontak darurat | **N** + hardcoded | `home_screen.dart:445–460` hardcoded (112, PUSDALOPS, Basarnas); `emergency-contacts/` 0 pemakaian | Data bisa usang; tidak ada sumber tunggal |
| Titik bantuan | **N** | `assistance-points/` 0 pemakaian | Peta tidak memuat posko |
| Panduan | **N** | `guides/` 0 pemakaian; `_bukuSakuBody` statis | Panduan tidak dari server |
| Berita | **N** | `news/` 0 pemakaian | Tidak ada layar berita |
| Dashboard | **N** | `dashboard/` 0 pemakaian; cuaca `'29°C · Cerah Berawan'` hardcoded `home_screen.dart:993` | Data dinamai "today" padahal statis |
| Vision — kirim laporan | **U** | `damage_report_repository.dart` POST; idempotensi terbukti via curl lokal (§9) | Belum dibuktikan dari Flutter |
| Vision — riwayat | **U** | `/my/` dipakai | Perlu uji isolasi antar-akun |
| Vision — verifikasi petugas | **U** | `officer/.../verify/` tanpa konsumen UI; terbukti via curl lokal | Alur petugas tanpa UI |
| Vision — classifier | Simulasi | `mock_damage_classifier.dart` `isSimulation => true`, dilabeli di 5 tempat UI | Jujur, sesuai Fase E |
| Peta — zona risiko | **P** | `fetchTsunamiZones()` dipakai; `catch → const []` | Empty ≠ gagal, sulit dibedakan |
| Peta — heatmap | **U** | `fetchDamageHeatmap()` dipakai; terbukti 0→1 titik via curl | Belum E2E dari Flutter |
| Peta — nearby | **N** | `map/nearby/` 0 pemakaian | — |
| Shelter / evakuasi | **P** | `shelters/tsunami/` dipakai; `mergeWithDefaults` mengembalikan katalog bawaan saat server kosong (`evacuation_location_service.dart:187`) | **Server kosong tidak bisa dibedakan** dari server gagal |
| Keluarga | **N** | 13 operasi backend; `keluarga_screen.dart:86` `_familyMembers` hardcoded; `family_assistance_screen.dart:83,122` hardcoded; `cannedResponses:465` | Fitur inti 100% mock |
| Suar SOS | **B** / keputusan | `home_screen.dart:277` koordinat statis; `:309` "SINYAL SOS TERKIRIM" tanpa jaringan; `:547` "terkirim via notifikasi & SMS" tanpa implementasi | **Klaim tidak benar.** BLE/sirene/strobo (`emergency_beacon_screen.dart`) 100% lokal dan sah tanpa backend |
| Pengaturan / aksesibilitas | **N** | `pengaturan_screen.dart` 0 referensi | Tidak tersimpan |
| Token kedaluwarsa | **U** | Tidak ada refresh call | Perilaku 401 belum terverifikasi |

### 5.1 Ringkasan kategori

| Kategori | Jumlah alur |
|---|---:|
| Integrated (dengan bukti E2E) | **0** |
| Partially Integrated | 5 |
| Not Integrated | 14 |
| Backend Missing / keputusan terbuka | 1 |
| Contract Mismatch | 1 |
| Unverified | 5 |

**Catatan skala:** angka di atas menghitung **alur bisnis** di tabel §5, bukan operasi API.
Untuk rekap **per operasi API (58)**, lihat `API_INTEGRATION_MATRIX.md` §10 — angka di sana
yang dipakai untuk perencanaan.


---

## 6. Technical debt

| ID | Uraian | Dampak | Prioritas |
|---|---|---|---|
| TD-01 | `register` client ≠ serializer (tanpa `password_confirm`) | Registrasi UI gagal | **P0** |
| TD-02 | Tidak ada refresh token di client | Sesi mati 60 menit | **P0** |
| TD-03 | `UserModel.toJson()`/`fromJson()` asimetris | Profil hilang dari cache | P1 |
| TD-04 | 6 layar utama 0 referensi API | 60% endpoint tidak terpakai | **P1** |
| TD-05 | Repository menelan error → `[]` (peta, evakuasi) | Empty vs gagal tidak terbedakan | P1 |
| TD-06 | `mergeWithDefaults` menang atas server saat kosong | Uji evakuasi "lulus palsu" | P1 |
| TD-07 | Business logic di view (`family/views.py` 236+ baris) | Sulit diuji terpisah | P2 |
| TD-08 | `select_for_update` tidak ada | Risiko race pada approve/transfer admin | P1 |
| TD-09 | 2 lint `info` di `pengaturan_screen.dart:653,720` | Analyze tidak bersih sesuai standar dokumen lama | P2 |
| TD-10 | Tidak ada CI (`.github/workflows` absen) | Regresi tidak terdeteksi otomatis | P1 |
| TD-11 | Token di `SharedPreferences`, bukan secure storage | Risiko ekstraksi token | **P0** |
| TD-12 | `BE-C1` `UploadPhotoView` 400-lewat-amplop-sukses | Kontrak tidak konsisten | P2 |
| TD-13 | Tidak ada satu pun `integration_test` Flutter | E2E tanpa bukti otomatis | P1 |
| TD-14 | `fallbackPadang` gempa M5.8 fiktif tanpa penanda "tidak diketahui" | Bias kognitif saat offline | **P0** |
| TD-15 | ADB ganda di sistem (dua path) | Deteksi device tidak stabil | P3 |

---

## 7. Security findings

Ditemukan **statis**; belum ada pengujian ofensif dijalankan. Tidak ada pengujian terhadap
lingkungan produksi.

| ID | Severity | Temuan | Bukti | Rekomendasi |
|---|---|---|---|---|
| SEC-01 | **High** | Klaim "SOS terkirim ke BPBD & SAR" tanpa transmisi | `home_screen.dart:309`, `:547` | Ganti jadi status lokal, atau bangun alur dispatch nyata. **Risiko keselamatan jiwa.** |
| SEC-02 | **High** | Token akses di `SharedPreferences` (plaintext) | `token_manager.dart` | Migrasi ke Keystore/Keychain |
| SEC-03 | **High** | Tidak ada refresh *dan* tidak ada penanganan 401 terpusat yang terbukti | grep `ApiConfig.refresh` = 0 | Tambah interceptor refresh + logout bersih |
| SEC-04 | Medium | Amplop error tidak konsisten (HTTP 400 dengan body sukses) | `accounts/views.py:108` | Perbaiki ke `raise ValidationError` |
| SEC-05 | Medium | Tidak ada `select_for_update` pada transisi keanggotaan keluarga | `family/views.py` | Analisis + terapkan bila terbukti konkurensi |
| SEC-06 | Medium | `SECURE_HSTS_SECONDS = 0` di produksi | `settings.py:271` | Aktifkan setelah domain stabil |
| SEC-07 | Medium | `ALLOW_REMOTE_TESTS` dibaca dari env; berpotensi aktif tak sengaja | `settings.py:132` | Kunci eksplisit `False` di produksi |
| SEC-08 | Medium | Upload foto Supabase: tipe/ukuran/otorisasi belum diverifikasi | `accounts/views.py:102–113` | MIME allowlist, batas ukuran, akses baca |
| SEC-09 | Low | Tidak ada rate limit khusus `officer/*` & `editor/*` | `settings.py:194` | Scope throttle terpisah |
| SEC-10 | Low | `AuditLog` ada, belum terbukti mencakup semua aksi sensitif | `apps/common/` | Petakan aksi sensitif → log |
| SEC-11 | Low | Traceback bila `DEBUG=True` terpasang keliru | `settings.py` | Guard eksplisit untuk `DEBUG` |
| SEC-12 | Info | Dependency belum diaudit kerentanan | `requirements.txt` | `pip-audit` / Dependabot |

**Bukan temuan (agar tidak salah baca):** `CsrfViewMiddleware` aktif,
`CORS_ALLOW_ALL_ORIGINS=False`, Argon2 aktif, blacklist refresh token aktif. Ini **bukan**
bukti keamanan menyeluruh — hanya kontrol yang sudah ada.

---

## 8. Data & seed

`seed_demo.py` sengaja membuat kontak dan titik bantuan `is_verified=False` /
`verification_status='unverified'` (alasan tercatat: BPBD belum mengonfirmasi).

Bukti runtime sebelumnya pada DB lokal:

| Sumber | Total | Tampil di API |
|---|---:|---:|
| `EmergencyContact` | 6 | 0 |
| `AssistancePoint` | 12 | 0 |

**Akibat:** 3 endpoint publik selalu `[]` dengan data seed:
`emergency-contacts/`, `assistance-points/`, `shelters/tsunami/`.

**Rekomendasi:** jangan memverifikasi data nyata secara massal. Gunakan **fixture sintetis**
di database test untuk QA.

---

## 9. Bukti runtime yang ada

Catat sebagai **bukti parsial**, bukan lulus QA.

| Cek | Hasil | Lingkup |
|---|---|---|
| `manage.py check` | 0 issue | lokal |
| `manage.py test` | 48 test OK | lokal, DB test |
| `migrate` + `seed_demo` | OK | lokal |
| `smoke_online.sh` ringkas | 8/8 lulus | lokal |
| `SMOKE_FULL=1` | lulus (setelah perbaikan script 1 baris) | lokal |
| Verifikasi petugas → heatmap | 0 → 1 titik | lokal |
| Backend Vercel | **500 di semua rute** | produksi |

**Belum pernah dijalankan:** `flutter test`, `flutter analyze` final, `flutter build`,
`integration_test`, uji perangkat fisik, uji konkurensi PostgreSQL, uji keamanan.

---

## 10. Kesimpulan audit

1. **Backend dewasa secara struktur**, tetapi 48 dari 58 operasi belum punya konsumen Flutter.
2. **Frontend belum terintegrasi luas**: hanya 4 domain (auth, vision, peta, evakuasi).
3. **Cacat konkret P0**: registrasi gagal (kontrak), tanpa refresh token, token plaintext,
   klaim SOS palsu, gempa fiktif.
4. **Blocker produksi**: backend Vercel 500.
5. **Tidak ada bukti QA** untuk modul mana pun. Status seluruh modul: `Not Started`.

Lihat `INTEGRATION_ROADMAP.md` untuk urutan kerja dan `API_INTEGRATION_MATRIX.md` untuk
peta konsumen per operasi.

Proxy role: `accounts/models.py:67` (`role in {OFFICER, SUPERADMIN}`), `:71` (`EDITOR`).
