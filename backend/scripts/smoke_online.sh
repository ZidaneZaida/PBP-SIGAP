#!/usr/bin/env bash
# Uji asap (smoke test) backend SIGAP yang sudah di-deploy.
#
# Pemakaian:
#   BASE_URL=https://pbp-sigap.vercel.app ./scripts/smoke_online.sh
#
# Opsional, untuk menguji alur laporan kerusakan end-to-end:
#   SMOKE_FULL=1 ./scripts/smoke_online.sh
#
# Skrip ini membuat akun uji beremail acak dan satu laporan kerusakan.
# Jangan dijalankan berulang terhadap database produksi yang datanya nyata
# tanpa pembersihan; data uji akan tersimpan sebagai laporan "menunggu verifikasi".

set -uo pipefail

BASE_URL="${BASE_URL:-https://pbp-sigap.vercel.app}"
BASE_URL="${BASE_URL%/}"
FAILED=0
TMP_BODY="$(mktemp)"
trap 'rm -f "$TMP_BODY"' EXIT

pass() { printf '  \033[32mOK\033[0m   %s\n' "$1"; }
fail() { printf '  \033[31mGAGAL\033[0m %s\n' "$1"; FAILED=$((FAILED + 1)); }

# request <metode> <path> [json] -> mencetak status HTTP, body di $TMP_BODY
request() {
  local method="$1" path="$2" body="${3:-}"
  # X-Forwarded-Proto meniru reverse proxy produksi: Django dengan DEBUG=False
  # melakukan redirect HTTPS, dan header ini membuat request dianggap aman.
  local args=(-sS -o "$TMP_BODY" -w '%{http_code}' -X "$method"
    -H 'X-Forwarded-Proto: https' "$BASE_URL$path")
  [[ -n "$body" ]] && args+=(-H 'Content-Type: application/json' -d "$body")
  curl "${args[@]}" 2>/dev/null || echo "000"
}

# expect <metode> <path> <status harapan> [json]
expect() {
  local method="$1" path="$2" want="$3" body="${4:-}"
  local got
  got="$(request "$method" "$path" "$body")"
  if [[ "$got" == "$want" ]]; then
    pass "$method $path -> $got"
  else
    fail "$method $path -> $got (harap $want)"
    head -c 200 "$TMP_BODY" 2>/dev/null | sed 's/^/         /'
    echo
  fi
}

echo "Target: $BASE_URL"

echo
echo "1. Endpoint dasar"
expect GET /api/health/ 200
expect GET /api/guides/ 200
expect GET /api/emergency-contacts/ 200
expect GET /api/alerts/latest/ 200
expect GET /api/map/risk-zones/ 200
expect GET /api/shelters/tsunami/ 200
expect GET /api/damage-reports/heatmap/ 200
expect GET /api/damage-reports/my/ 401

if [[ "${SMOKE_FULL:-0}" != "1" ]]; then
  echo
  echo "Lewati uji alur (set SMOKE_FULL=1 untuk menjalankannya)."
  [[ "$FAILED" -eq 0 ]] && echo "Semua pemeriksaan lulus." || echo "$FAILED pemeriksaan gagal."
  exit $(( FAILED > 0 ))
fi

echo
echo "2. Registrasi & login warga uji"
EMAIL="smoke+$(date +%s)@sigap.test"
PASSWORD="SmokeTest2026!"
REG="$(request POST /api/auth/register/ "{\"email\":\"$EMAIL\",\"password\":\"$PASSWORD\",\"full_name\":\"Smoke Test\",\"password_confirm\":\"$PASSWORD\"}")"
if [[ "$REG" == "201" || "$REG" == "200" ]]; then
  pass "POST /api/auth/register/ -> $REG"
else
  fail "POST /api/auth/register/ -> $REG"
  head -c 300 "$TMP_BODY"; echo
fi

LOGIN_CODE="$(request POST /api/auth/login/ "{\"email\":\"$EMAIL\",\"password\":\"$PASSWORD\"}")"
ACCESS="$(python3 -c 'import json,sys;d=json.load(open(sys.argv[1]));print(((d.get("data") or {}).get("tokens") or {}).get("access",""))' "$TMP_BODY" 2>/dev/null || echo "")"
if [[ -n "$ACCESS" ]]; then
  pass "POST /api/auth/login/ -> token diterima"
else
  fail "POST /api/auth/login/ -> $LOGIN_CODE tanpa token"
  exit 1
fi

echo
echo "3. Sinkronisasi laporan kerusakan (warga)"
CLIENT_ID="vision_smoke_$(date +%s)"
REPORT="{\"client_report_id\":\"$CLIENT_ID\",\"latitude\":-0.9481,\"longitude\":100.3529,\"damage_level\":\"moderate\",\"confidence_score\":0.82,\"description\":\"Laporan uji asap otomatis.\"}"
CODE="$(curl -sS -o "$TMP_BODY" -w '%{http_code}' -X POST "$BASE_URL/api/damage-reports/" \
  -H 'X-Forwarded-Proto: https' -H "Authorization: Bearer $ACCESS" \
  -H 'Content-Type: application/json' -d "$REPORT" 2>/dev/null)"
[[ "$CODE" == "201" ]] && pass "POST /api/damage-reports/ -> 201" || { fail "POST /api/damage-reports/ -> $CODE"; head -c 300 "$TMP_BODY"; echo; }

echo "   kirim ulang dengan client_report_id sama (uji idempotensi)"
CODE2="$(curl -sS -o "$TMP_BODY" -w '%{http_code}' -X POST "$BASE_URL/api/damage-reports/" \
  -H 'X-Forwarded-Proto: https' -H "Authorization: Bearer $ACCESS" \
  -H 'Content-Type: application/json' -d "$REPORT" 2>/dev/null)"
[[ "$CODE2" == "200" ]] && pass "retry -> 200 (tidak menggandakan)" || fail "retry -> $CODE2 (harap 200)"

echo "   riwayat milik sendiri"
CODE="$(curl -sS -o "$TMP_BODY" -w '%{http_code}' "$BASE_URL/api/damage-reports/my/" \
  -H 'X-Forwarded-Proto: https' -H "Authorization: Bearer $ACCESS" 2>/dev/null)"
[[ "$CODE" == "200" ]] && pass "GET /api/damage-reports/my/ -> 200" || fail "GET /api/damage-reports/my/ -> $CODE"

echo "   verifikasi petugas harus ditolak untuk warga"
CODE="$(curl -sS -o "$TMP_BODY" -w '%{http_code}' "$BASE_URL/api/officer/damage-reports/pending/" \
  -H 'X-Forwarded-Proto: https' -H "Authorization: Bearer $ACCESS" 2>/dev/null)"
[[ "$CODE" == "403" ]] && pass "antrean petugas -> 403 (sesuai harapan)" || fail "antrean petugas -> $CODE (harap 403)"

echo
[[ "$FAILED" -eq 0 ]] && echo "Semua pemeriksaan lulus." || echo "$FAILED pemeriksaan gagal."
exit $(( FAILED > 0 ))
