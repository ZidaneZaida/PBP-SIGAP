#!/usr/bin/env bash
# Menyiapkan database produksi (Neon/Supabase) untuk backend SIGAP.
#
# Yang dilakukan: cek koneksi -> migrasi -> seed data demo.
# AKTIFKAN dengan sengaja: skrip ini MENGUBAH database tujuan.
#
# Pemakaian:
#   cd backend
#   ./server-django/bin/python manage.py showmigrations   # lihat dulu
#   DATABASE_URL='postgresql://...' ./scripts/prepare_online_db.sh
#
# PERINGATAN: seed_demo membuat akun demo dengan sandi yang diketahui publik.
# Di database produksi, jalankan dengan SKIP_SEED=1 setelah akun demo dihapus
# atau ganti sandinya.

set -euo pipefail

if [[ -z "${DATABASE_URL:-}" ]]; then
  echo "DATABASE_URL belum diset. Ambil dari dashboard Neon/Vercel." >&2
  exit 1
fi

PY="${PY:-./server-django/bin/python}"

echo "1/3 Memeriksa koneksi database"
"$PY" - <<'PYCODE'
import os
import psycopg

url = os.environ["DATABASE_URL"]
with psycopg.connect(url, connect_timeout=15) as conn, conn.cursor() as cur:
    cur.execute("select current_database()")
    print("   terhubung ke:", cur.fetchone()[0])
PYCODE

echo "2/3 Menjalankan migrasi"
"$PY" manage.py migrate --noinput

if [[ "${SKIP_SEED:-0}" == "1" ]]; then
  echo "3/3 Seed dilewati (SKIP_SEED=1)"
else
  echo "3/3 Seed data demo (idempoten: aman diulang)"
  "$PY" manage.py seed_demo
fi

echo
echo "Selesai. Periksa dengan:"
echo "  BASE_URL=\"\$URL_VERCEL\" ./scripts/smoke_online.sh"
