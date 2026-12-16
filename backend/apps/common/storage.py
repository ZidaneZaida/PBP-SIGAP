"""Utilitas validasi dan unggahan gambar ke S3-compatible (Neon) atau Supabase."""

import hashlib
import hmac
import logging
import re
from datetime import UTC, datetime
from urllib.parse import quote, urlsplit

import requests
from django.conf import settings
from rest_framework.exceptions import ValidationError

logger = logging.getLogger(__name__)

MAX_IMAGE_BYTES = 5 * 1024 * 1024
ALLOWED_IMAGE_TYPES = {"image/jpeg": "jpg", "image/png": "png"}
_NEON_REGION_RE = re.compile(r"\.storage\.[^.]+\.([a-z0-9-]+)\.aws\.neon\.tech$")
_S3_ERROR_CODE_RE = re.compile(r"<Code>([^<]+)</Code>")


def has_valid_image_magic(content_type: str, raw_bytes: bytes) -> bool:
    """Verifikasi magic bytes berkas gambar sesuai MIME tipe tanpa Pillow."""
    if content_type == "image/jpeg":
        return raw_bytes.startswith(b"\xff\xd8\xff")
    if content_type == "image/png":
        return raw_bytes.startswith(b"\x89PNG\r\n\x1a\n")
    return False


def validate_image_upload(
    uploaded_file,
    *,
    field_name: str = "image",
    max_bytes: int = MAX_IMAGE_BYTES,
) -> tuple[bytes, str, str]:
    """Validasi MIME, ukuran, dan magic bytes unggahan gambar."""
    content_type = uploaded_file.content_type
    if content_type not in ALLOWED_IMAGE_TYPES:
        raise ValidationError({field_name: ["Format harus JPEG atau PNG."]})
    if uploaded_file.size > max_bytes:
        raise ValidationError({field_name: ["Ukuran maksimum 5 MB."]})

    raw_bytes = uploaded_file.read()
    if len(raw_bytes) > max_bytes:
        raise ValidationError({field_name: ["Ukuran maksimum 5 MB."]})
    if not has_valid_image_magic(content_type, raw_bytes):
        raise ValidationError(
            {field_name: ["Isi berkas tidak sesuai format JPEG atau PNG."]}
        )

    return raw_bytes, content_type, ALLOWED_IMAGE_TYPES[content_type]


def _normalize_s3_region(region: str, endpoint_url: str) -> str:
    """Normalisasi kode region AWS dari format Neon Console atau host endpoint."""
    cleaned = (region or "").strip()
    if cleaned.startswith("aws-"):
        cleaned = cleaned[4:]
    if cleaned:
        return cleaned

    raw_endpoint = (endpoint_url or "").strip()
    if raw_endpoint and "://" not in raw_endpoint:
        raw_endpoint = f"https://{raw_endpoint}"
    host = urlsplit(raw_endpoint).hostname or ""
    match = _NEON_REGION_RE.search(host.lower())
    if match:
        return match.group(1)
    return "ap-southeast-1"


def _extract_s3_error_code(body: str) -> str:
    """Ambil kode error ringkas dari XML S3 tanpa membocorkan informasi sensitif."""
    match = _S3_ERROR_CODE_RE.search(body or "")
    return match.group(1).strip() if match else "unknown"


def is_s3_configured() -> bool:
    """Periksa apakah kredensial object storage S3-compatible sudah terpasang."""
    return bool(
        (settings.AWS_ENDPOINT_URL_S3 or "").strip()
        and (settings.AWS_ACCESS_KEY_ID or "").strip()
        and (settings.AWS_SECRET_ACCESS_KEY or "").strip()
    )


def is_supabase_configured() -> bool:
    """Periksa apakah kredensial Supabase Storage (fallback) sudah terpasang."""
    return bool(
        (settings.SUPABASE_URL or "").strip()
        and (settings.SUPABASE_SERVICE_KEY or "").strip()
    )


def _hmac_sha256(key: bytes, msg: str) -> bytes:
    """Hitung digest HMAC-SHA256 biner untuk derivasi kunci AWS SigV4."""
    return hmac.new(key, msg.encode("utf-8"), hashlib.sha256).digest()


def sign_s3_put(
    *,
    endpoint_url: str,
    bucket: str,
    key: str,
    data: bytes,
    content_type: str,
    region: str,
    access_key: str,
    secret_key: str,
    now: datetime | None = None,
) -> tuple[str, dict[str, str]]:
    """Bangun URL path-style dan header otorisasi AWS SigV4 untuk PUT objek S3."""
    clean_endpoint = endpoint_url.strip().rstrip("/")
    if not clean_endpoint.startswith(("http://", "https://")):
        clean_endpoint = f"https://{clean_endpoint}"
    clean_bucket = bucket.strip().strip("/")
    clean_region = _normalize_s3_region(region, clean_endpoint)
    clean_access_key = access_key.strip()
    clean_secret_key = secret_key.strip()

    parsed = urlsplit(clean_endpoint)
    host = parsed.netloc
    base_path = parsed.path.rstrip("/")

    encoded_bucket = quote(clean_bucket, safe="")
    encoded_key = quote(key.lstrip("/"), safe="/")
    if base_path.endswith(f"/{encoded_bucket}"):
        canonical_uri = f"{base_path}/{encoded_key}"
    else:
        canonical_uri = f"{base_path}/{encoded_bucket}/{encoded_key}"
    url = f"{parsed.scheme}://{host}{canonical_uri}"

    utc_now = (now or datetime.now(UTC)).astimezone(UTC)
    amz_date = utc_now.strftime("%Y%m%dT%H%M%SZ")
    date_stamp = utc_now.strftime("%Y%m%d")

    payload_hash = hashlib.sha256(data).hexdigest()
    canonical_headers = (
        f"content-type:{content_type}\n"
        f"host:{host}\n"
        f"x-amz-content-sha256:{payload_hash}\n"
        f"x-amz-date:{amz_date}\n"
    )
    signed_headers = "content-type;host;x-amz-content-sha256;x-amz-date"
    canonical_request = (
        f"PUT\n{canonical_uri}\n\n{canonical_headers}\n{signed_headers}\n{payload_hash}"
    )

    credential_scope = f"{date_stamp}/{clean_region}/s3/aws4_request"
    request_hash = hashlib.sha256(canonical_request.encode("utf-8")).hexdigest()
    string_to_sign = f"AWS4-HMAC-SHA256\n{amz_date}\n{credential_scope}\n{request_hash}"

    k_date = _hmac_sha256(f"AWS4{clean_secret_key}".encode(), date_stamp)
    k_region = _hmac_sha256(k_date, clean_region)
    k_service = _hmac_sha256(k_region, "s3")
    k_signing = _hmac_sha256(k_service, "aws4_request")
    signature = hmac.new(
        k_signing, string_to_sign.encode("utf-8"), hashlib.sha256
    ).hexdigest()

    headers = {
        "Content-Type": content_type,
        "x-amz-content-sha256": payload_hash,
        "x-amz-date": amz_date,
        "Authorization": (
            f"AWS4-HMAC-SHA256 Credential={clean_access_key}/{credential_scope}, "
            f"SignedHeaders={signed_headers}, Signature={signature}"
        ),
    }
    return url, headers


def upload_public_object(
    *,
    s3_bucket: str,
    supabase_bucket: str,
    key: str,
    data: bytes,
    content_type: str,
    label: str = "foto",
) -> str:
    """Unggah objek gambar ke Neon S3 (prioritas) atau Supabase lalu kembalikan URL publik."""
    if is_s3_configured():
        endpoint_url = settings.AWS_ENDPOINT_URL_S3.strip()
        bucket = s3_bucket.strip()
        region = _normalize_s3_region(settings.AWS_REGION, endpoint_url)
        url, headers = sign_s3_put(
            endpoint_url=endpoint_url,
            bucket=bucket,
            key=key,
            data=data,
            content_type=content_type,
            region=region,
            access_key=settings.AWS_ACCESS_KEY_ID,
            secret_key=settings.AWS_SECRET_ACCESS_KEY,
        )
        try:
            response = requests.put(url, headers=headers, data=data, timeout=15)
        except requests.RequestException as exc:
            logger.error("Upload %s S3 gagal: %s", label, type(exc).__name__)
            raise ValidationError("Gagal mengunggah foto. Coba lagi.") from exc
        if response.status_code >= 400:
            logger.error(
                "Upload %s S3 gagal: status=%s code=%s bucket=%s region=%s",
                label,
                response.status_code,
                _extract_s3_error_code(response.text),
                bucket,
                region,
            )
            raise ValidationError("Gagal mengunggah foto. Coba lagi.")
        return url

    if is_supabase_configured():
        base = settings.SUPABASE_URL.strip().rstrip("/")
        clean_bucket = supabase_bucket.strip()
        clean_key = key.lstrip("/")
        upload_url = f"{base}/storage/v1/object/{clean_bucket}/{clean_key}"
        try:
            response = requests.post(
                upload_url,
                headers={
                    "Authorization": f"Bearer {settings.SUPABASE_SERVICE_KEY.strip()}",
                    "Content-Type": content_type,
                    "x-upsert": "true",
                },
                data=data,
                timeout=15,
            )
        except requests.RequestException as exc:
            logger.error("Upload %s Supabase gagal: %s", label, type(exc).__name__)
            raise ValidationError("Gagal mengunggah foto. Coba lagi.") from exc
        if response.status_code >= 400:
            logger.error(
                "Upload %s Supabase gagal: %s %s",
                label,
                response.status_code,
                response.text[:200],
            )
            raise ValidationError("Gagal mengunggah foto. Coba lagi.")
        return f"{base}/storage/v1/object/public/{clean_bucket}/{clean_key}"

    raise ValidationError("Penyimpanan foto belum dikonfigurasi.")
