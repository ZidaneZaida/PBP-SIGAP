"""Utilitas validasi dan unggahan gambar ke S3-compatible (Neon) atau Supabase."""

import hashlib
import hmac
import logging
from datetime import UTC, datetime
from urllib.parse import quote, urlsplit

import requests
from django.conf import settings
from rest_framework.exceptions import ValidationError

logger = logging.getLogger(__name__)

MAX_IMAGE_BYTES = 5 * 1024 * 1024
ALLOWED_IMAGE_TYPES = {"image/jpeg": "jpg", "image/png": "png"}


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


def is_s3_configured() -> bool:
    """Periksa apakah kredensial object storage S3-compatible sudah terpasang."""
    return bool(
        settings.AWS_ENDPOINT_URL_S3
        and settings.AWS_ACCESS_KEY_ID
        and settings.AWS_SECRET_ACCESS_KEY
    )


def is_supabase_configured() -> bool:
    """Periksa apakah kredensial Supabase Storage (fallback) sudah terpasang."""
    return bool(settings.SUPABASE_URL and settings.SUPABASE_SERVICE_KEY)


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
    parsed = urlsplit(endpoint_url.rstrip("/"))
    host = parsed.netloc
    base_path = parsed.path.rstrip("/")

    encoded_bucket = quote(bucket.strip("/"), safe="")
    encoded_key = quote(key.lstrip("/"), safe="/")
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

    credential_scope = f"{date_stamp}/{region}/s3/aws4_request"
    request_hash = hashlib.sha256(canonical_request.encode("utf-8")).hexdigest()
    string_to_sign = f"AWS4-HMAC-SHA256\n{amz_date}\n{credential_scope}\n{request_hash}"

    k_date = _hmac_sha256(f"AWS4{secret_key}".encode(), date_stamp)
    k_region = _hmac_sha256(k_date, region)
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
            f"AWS4-HMAC-SHA256 Credential={access_key}/{credential_scope}, "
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
        url, headers = sign_s3_put(
            endpoint_url=settings.AWS_ENDPOINT_URL_S3,
            bucket=s3_bucket,
            key=key,
            data=data,
            content_type=content_type,
            region=settings.AWS_REGION or "ap-southeast-1",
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
                "Upload %s S3 gagal: %s %s",
                label,
                response.status_code,
                response.text[:200],
            )
            raise ValidationError("Gagal mengunggah foto. Coba lagi.")
        return url

    if is_supabase_configured():
        base = settings.SUPABASE_URL.rstrip("/")
        clean_key = key.lstrip("/")
        upload_url = f"{base}/storage/v1/object/{supabase_bucket}/{clean_key}"
        try:
            response = requests.post(
                upload_url,
                headers={
                    "Authorization": f"Bearer {settings.SUPABASE_SERVICE_KEY}",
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
        return f"{base}/storage/v1/object/public/{supabase_bucket}/{clean_key}"

    raise ValidationError("Penyimpanan foto belum dikonfigurasi.")
