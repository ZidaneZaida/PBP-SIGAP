"""Settings SIGAP — satu file, dibedakan lewat environment variable."""

import sys
from datetime import timedelta
from pathlib import Path

import dj_database_url
import environ
from django.core.exceptions import ImproperlyConfigured

BASE_DIR = Path(__file__).resolve().parent.parent

env = environ.Env()
environ.Env.read_env(BASE_DIR / ".env")

SECRET_KEY = env("SECRET_KEY", default="dev-insecure-key")
DEBUG = env.bool("DEBUG", default=False)

# --------------------------------------------------------------------------
# Guard SECRET_KEY produksi — gagal cepat lebih baik daripada jalan dengan
# kunci yang bisa ditebak (memungkinkan pemalsuan token sesi/JWT).
# --------------------------------------------------------------------------
if not DEBUG and "test" not in sys.argv:
    # Perlakukan perintah yang hanya membangun artefak statis seperti "test":
    # koleksi static tidak memakai SECRET_KEY untuk menandatangani apa pun.
    _artifact_only_command = any(
        cmd in sys.argv for cmd in ("collectstatic", "findstatic")
    )
    if (
        not SECRET_KEY
        or SECRET_KEY == "dev-insecure-key"
        or (
            len(SECRET_KEY) < 50
            and not _artifact_only_command
            and not env.bool("ALLOW_SHORT_SECRET_KEY", default=False)
        )
    ):
        raise ImproperlyConfigured(
            "SECRET_KEY wajib diisi dengan string acak minimal 50 karakter "
            "saat DEBUG=False. Untuk build artefak statis (collectstatic saat "
            "CI) set ALLOW_SHORT_SECRET_KEY=True. Contoh generate: "
            "python -c \"import secrets; print(secrets.token_urlsafe(64))\""
        )

ALLOWED_HOSTS = env.list(
    "ALLOWED_HOSTS",
    default=["localhost", "127.0.0.1", ".onrender.com", ".vercel.app"],
)
# Tambahkan hostname persis dari runtime Vercel bila tersedia agar
# DisallowedHost tidak muncul ketika ALLOWED_HOSTS di env hanya berisi host lain.
for _vercel_host in (
    env("VERCEL_PROJECT_PRODUCTION_URL", default="").strip(),
    env("VERCEL_URL", default="").strip(),
):
    _clean_host = (
        _vercel_host.removeprefix("https://").removeprefix("http://").strip("/")
    )
    if _clean_host and _clean_host not in ALLOWED_HOSTS:
        ALLOWED_HOSTS.append(_clean_host)

# --------------------------------------------------------------------------
# Applications
# --------------------------------------------------------------------------
DJANGO_APPS = [
    "django.contrib.admin",
    "django.contrib.auth",
    "django.contrib.contenttypes",
    "django.contrib.sessions",
    "django.contrib.messages",
    "django.contrib.staticfiles",
]

THIRD_PARTY_APPS = [
    "corsheaders",
    "rest_framework",
    "rest_framework_simplejwt.token_blacklist",
]

LOCAL_APPS = [
    "apps.common",
    "apps.accounts",
    "apps.alerts",
    "apps.news",
    "apps.map",
    "apps.guides",
    "apps.family",
    "apps.notifications",
    "apps.damage_assessment",
]

INSTALLED_APPS = DJANGO_APPS + THIRD_PARTY_APPS + LOCAL_APPS

MIDDLEWARE = [
    "django.middleware.security.SecurityMiddleware",
    "whitenoise.middleware.WhiteNoiseMiddleware",
    "corsheaders.middleware.CorsMiddleware",
    "django.contrib.sessions.middleware.SessionMiddleware",
    "django.middleware.common.CommonMiddleware",
    "django.middleware.csrf.CsrfViewMiddleware",
    "django.contrib.auth.middleware.AuthenticationMiddleware",
    "django.contrib.messages.middleware.MessageMiddleware",
    "django.middleware.clickjacking.XFrameOptionsMiddleware",
]

ROOT_URLCONF = "config.urls"

TEMPLATES = [
    {
        "BACKEND": "django.template.backends.django.DjangoTemplates",
        "DIRS": [BASE_DIR / "templates"],
        "APP_DIRS": True,
        "OPTIONS": {
            "context_processors": [
                "django.template.context_processors.debug",
                "django.template.context_processors.request",
                "django.contrib.auth.context_processors.auth",
                "django.contrib.messages.context_processors.messages",
            ],
        },
    },
]

WSGI_APPLICATION = "config.wsgi.application"
ASGI_APPLICATION = "config.asgi.application"

# --------------------------------------------------------------------------
# Database
#
# `DATABASE_URL` (Postgres/Neon) dipakai bila tersedia; tanpa itu development
# memakai SQLite lokal. Vercel/Render tidak punya filesystem persisten, jadi
# deployment WAJIB menyetel DATABASE_URL — kalau tidak, data hilang tiap deploy.
# --------------------------------------------------------------------------
DATABASE_URL = env("DATABASE_URL", default="")

if DATABASE_URL:
    DATABASES = {
        "default": dj_database_url.parse(
            DATABASE_URL,
            conn_max_age=env.int("CONN_MAX_AGE", default=0),
            conn_health_checks=env.bool("CONN_HEALTH_CHECKS", default=True),
        )
    }
else:
    DATABASES = {
        "default": {
            "ENGINE": "django.db.backends.sqlite3",
            "NAME": BASE_DIR / "db.sqlite3",
        }
    }
    # Vercel/Render menjalankan kode dari filesystem read-only. Tanpa
    # DATABASE_URL, SQLite akan gagal saat menulis dan gejalanya cuma 500 tanpa
    # penjelasan. Gagalkan lebih awal dengan pesan yang bisa ditindaklanjuti.
    if env.bool("REQUIRE_DATABASE_URL", default=False):
        raise ImproperlyConfigured(
            "DATABASE_URL wajib diisi di environment deployment ini. "
            "SQLite tidak dapat dipakai pada filesystem read-only (Vercel/Render)."
        )

if DATABASES["default"]["ENGINE"] == "django.db.backends.sqlite3":
    _db_name = DATABASES["default"].get("NAME")
    if _db_name and not Path(_db_name).is_absolute():
        DATABASES["default"]["NAME"] = str(BASE_DIR / _db_name)

TEST_DB_NAME = env("TEST_DB_NAME", default="")
if TEST_DB_NAME:
    DATABASES["default"]["TEST"] = {"NAME": TEST_DB_NAME}

if "test" in sys.argv:
    # Pengaman: test TIDAK PERNAH menyentuh database remote kecuali diminta
    # eksplisit lewat TEST_DB_NAME. `manage.py test` dengan DATABASE_URL produksi
    # akan memakai SQLite sementara, sehingga data di Neon/Supabase tetap utuh.
    if DATABASES["default"]["ENGINE"] == "django.db.backends.postgresql" and not TEST_DB_NAME:
        DATABASES["default"] = {
            "ENGINE": "django.db.backends.sqlite3",
            "NAME": ":memory:",
        }
    _host = str(DATABASES["default"].get("HOST") or "")
    if _host not in {"", "localhost", "127.0.0.1"} and not env.bool(
        "ALLOW_REMOTE_TESTS", default=False
    ):
        raise ImproperlyConfigured(
            f"Test diarahkan ke database remote ({_host}). "
            "Set ALLOW_REMOTE_TESTS=True hanya bila DB tersebut bukan produksi."
        )

DATABASES["default"]["CONN_MAX_AGE"] = env.int("CONN_MAX_AGE", default=0)
DATABASES["default"]["DISABLE_SERVER_SIDE_CURSORS"] = True
DATABASES["default"]["CONN_HEALTH_CHECKS"] = env.bool(
    "CONN_HEALTH_CHECKS", default=True
)

# Konfigurasi koneksi PostgreSQL (Neon / Supabase)
if DATABASES["default"]["ENGINE"] == "django.db.backends.postgresql":
    DATABASES["default"].setdefault("OPTIONS", {}).update({
        "connect_timeout": 10,
    })

DEFAULT_AUTO_FIELD = "django.db.models.BigAutoField"

# --------------------------------------------------------------------------
# Auth
# --------------------------------------------------------------------------
AUTH_USER_MODEL = "accounts.User"

AUTH_PASSWORD_VALIDATORS = [
    {"NAME": "django.contrib.auth.password_validation.UserAttributeSimilarityValidator"},
    {
        "NAME": "django.contrib.auth.password_validation.MinimumLengthValidator",
        "OPTIONS": {"min_length": 8},
    },
    {"NAME": "django.contrib.auth.password_validation.CommonPasswordValidator"},
    {"NAME": "django.contrib.auth.password_validation.NumericPasswordValidator"},
]

PASSWORD_HASHERS = [
    "django.contrib.auth.hashers.Argon2PasswordHasher",
    "django.contrib.auth.hashers.PBKDF2PasswordHasher",
]

# --------------------------------------------------------------------------
# DRF
# --------------------------------------------------------------------------
REST_FRAMEWORK = {
    "DEFAULT_AUTHENTICATION_CLASSES": [
        "rest_framework_simplejwt.authentication.JWTAuthentication",
    ],
    "DEFAULT_PERMISSION_CLASSES": ["rest_framework.permissions.AllowAny"],
    "DEFAULT_RENDERER_CLASSES": ["apps.common.renderers.ApiJSONRenderer"],
    "DEFAULT_PAGINATION_CLASS": "apps.common.pagination.ApiPageNumberPagination",
    "PAGE_SIZE": 10,
    "EXCEPTION_HANDLER": "apps.common.exceptions.api_exception_handler",
    "DEFAULT_THROTTLE_CLASSES": ["rest_framework.throttling.AnonRateThrottle"],
    # Jendela bebas (mis. 5/10min) ditangani apps.common.throttling.
    "DEFAULT_THROTTLE_RATES": {
        "anon": "120/min",
        "login": "5/10min",
        "register": "20/hour",
        "password_reset": "5/hour",
        "password_reset_confirm": "10/hour",
        "password_change": "5/hour",
        "account_delete": "5/hour",
        # Laporan kerusakan dikirim saat koneksi pulih; batas longgar tapi
        # tetap mencegah satu klien membanjiri antrean verifikasi BPBD.
        "damage_report": "30/hour",
        # Heatmap publik: endpoint agregasi, wajib dibatasi per IP.
        "public_heatmap": "60/min",
    },
    "TEST_REQUEST_DEFAULT_FORMAT": "json",
}

SIMPLE_JWT = {
    "ACCESS_TOKEN_LIFETIME": timedelta(
        minutes=env.int("ACCESS_TOKEN_LIFETIME_MINUTES", default=60)
    ),
    "REFRESH_TOKEN_LIFETIME": timedelta(
        days=env.int("REFRESH_TOKEN_LIFETIME_DAYS", default=7)
    ),
    "ROTATE_REFRESH_TOKENS": True,
    "BLACKLIST_AFTER_ROTATION": True,
    "AUTH_HEADER_TYPES": ("Bearer",),
    "USER_ID_FIELD": "id",
    "USER_ID_CLAIM": "user_id",
}

# --------------------------------------------------------------------------
# Cache — LocMem (satu instance, tanpa Redis)
# --------------------------------------------------------------------------
CACHES = {
    "default": {
        "BACKEND": "django.core.cache.backends.locmem.LocMemCache",
        "LOCATION": "sigap",
    }
}
BMKG_CACHE_TTL = env.int("BMKG_CACHE_TTL", default=60)

# --------------------------------------------------------------------------
# i18n
# --------------------------------------------------------------------------
LANGUAGE_CODE = "id"
TIME_ZONE = "Asia/Jakarta"
USE_I18N = True
USE_TZ = True

# --------------------------------------------------------------------------
# Static files (WhiteNoise)
# --------------------------------------------------------------------------
STATIC_URL = "/static/"
STATIC_ROOT = BASE_DIR / "staticfiles"
STORAGES = {
    "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
    "staticfiles": {"BACKEND": "whitenoise.storage.CompressedStaticFilesStorage"},
}

# --------------------------------------------------------------------------
# CORS & proxy
# --------------------------------------------------------------------------
CORS_ALLOWED_ORIGINS = env.list("CORS_ALLOWED_ORIGINS", default=[])
CORS_ALLOW_ALL_ORIGINS = False
if DEBUG:
    CORS_ALLOWED_ORIGIN_REGEXES = [
        r"^http://(localhost|127\.0\.0\.1)(:\d+)?$",
    ]

# Render berjalan di belakang proxy; tanpa ini rate limit per-IP salah hitung.
NUM_PROXIES = env.int("NUM_PROXIES", default=1)
SECURE_PROXY_SSL_HEADER = ("HTTP_X_FORWARDED_PROTO", "https")

if not DEBUG and "test" not in sys.argv:
    SECURE_SSL_REDIRECT = env.bool("SECURE_SSL_REDIRECT", default=True)
    SESSION_COOKIE_SECURE = True
    CSRF_COOKIE_SECURE = True
    # Default aman untuk produksi; set SECURE_HSTS_SECONDS=0 lewat env bila
    # perlu rollback cepat (mis. sertifikat salah konfigurasi).
    SECURE_HSTS_SECONDS = env.int("SECURE_HSTS_SECONDS", default=31536000)
    SECURE_HSTS_INCLUDE_SUBDOMAINS = env.bool(
        "SECURE_HSTS_INCLUDE_SUBDOMAINS", default=True
    )
    SECURE_HSTS_PRELOAD = env.bool("SECURE_HSTS_PRELOAD", default=True)

CSRF_TRUSTED_ORIGINS = env.list("CSRF_TRUSTED_ORIGINS", default=[])
for _vercel_host in (
    env("VERCEL_PROJECT_PRODUCTION_URL", default="").strip(),
    env("VERCEL_URL", default="").strip(),
):
    _clean_host = (
        _vercel_host.removeprefix("https://").removeprefix("http://").strip("/")
    )
    if _clean_host:
        _origin = f"https://{_clean_host}"
        if _origin not in CSRF_TRUSTED_ORIGINS:
            CSRF_TRUSTED_ORIGINS.append(_origin)

# --------------------------------------------------------------------------
# Email — Brevo port 2525 di produksi, console saat dev
# --------------------------------------------------------------------------
EMAIL_HOST = env("EMAIL_HOST", default="")
EMAIL_PORT = env.int("EMAIL_PORT", default=2525)
EMAIL_HOST_USER = env("EMAIL_HOST_USER", default="")
EMAIL_HOST_PASSWORD = env("EMAIL_HOST_PASSWORD", default="")
EMAIL_USE_TLS = env.bool("EMAIL_USE_TLS", default=True)
DEFAULT_FROM_EMAIL = env("DEFAULT_FROM_EMAIL", default="SIGAP <no-reply@sigap.app>")
EMAIL_BACKEND = (
    "django.core.mail.backends.smtp.EmailBackend"
    if EMAIL_HOST and EMAIL_HOST_USER
    else "django.core.mail.backends.console.EmailBackend"
)

# --------------------------------------------------------------------------
# Integrasi eksternal
# --------------------------------------------------------------------------
FIREBASE_CREDENTIALS_JSON = env("FIREBASE_CREDENTIALS_JSON", default="")

AWS_ENDPOINT_URL_S3 = env("AWS_ENDPOINT_URL_S3", default="")
AWS_ACCESS_KEY_ID = env("AWS_ACCESS_KEY_ID", default="")
AWS_SECRET_ACCESS_KEY = env("AWS_SECRET_ACCESS_KEY", default="")
AWS_REGION = env("AWS_REGION", default="ap-southeast-1")
S3_BUCKET_AVATARS = env("S3_BUCKET_AVATARS", default="avatars")
S3_BUCKET_DAMAGE = env("S3_BUCKET_DAMAGE", default="damage-reports")

SUPABASE_URL = env("SUPABASE_URL", default="")
SUPABASE_SERVICE_KEY = env("SUPABASE_SERVICE_KEY", default="")
SUPABASE_BUCKET_AVATARS = env("SUPABASE_BUCKET_AVATARS", default="avatars")
SUPABASE_BUCKET_DAMAGE = env("SUPABASE_BUCKET_DAMAGE", default="damage-reports")

INTERNAL_SYNC_TOKEN = env("INTERNAL_SYNC_TOKEN", default="")

# Kontak di /privacy/, /terms/, /account-deletion/.
# ponytail: default placeholder; wajib diisi env sebelum URL dipakai di Play Console.
LEGAL_CONTACT_NAME = env("LEGAL_CONTACT_NAME", default="Tim SIGAP")
LEGAL_CONTACT_EMAIL = env("LEGAL_CONTACT_EMAIL", default="") or "[EMAIL KONTAK]"
LEGAL_EFFECTIVE_DATE = env("LEGAL_EFFECTIVE_DATE", default="7 Desember 2026")
FRONTEND_BASE_URL = env("FRONTEND_BASE_URL", default="http://localhost:3000")
PUBLIC_BASE_URL = env(
    "PUBLIC_BASE_URL",
    default=env("FRONTEND_BASE_URL", default="http://localhost:8000"),
)

BMKG_GEMPA_URL = env(
    "BMKG_GEMPA_URL",
    default="https://data.bmkg.go.id/DataMKG/TEWS/gempadirasakan.json",
)
PADANG_LAT = env.float("PADANG_LAT", default=-0.9492)
PADANG_LON = env.float("PADANG_LON", default=100.3543)
PADANG_RADIUS_KM = env.int("PADANG_RADIUS_KM", default=300)

# --------------------------------------------------------------------------
# Logging
# --------------------------------------------------------------------------
LOGGING = {
    "version": 1,
    "disable_existing_loggers": False,
    "formatters": {
        "simple": {"format": "{levelname} {asctime} {name} {message}", "style": "{"},
    },
    "handlers": {
        "console": {"class": "logging.StreamHandler", "formatter": "simple"},
    },
    "root": {"handlers": ["console"], "level": env("LOG_LEVEL", default="INFO")},
}
