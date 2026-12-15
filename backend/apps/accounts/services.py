"""Layanan akun: email reset password + upload foto ke S3/Supabase."""

import uuid

from django.conf import settings
from django.contrib.auth.tokens import default_token_generator
from django.core.mail import send_mail
from django.utils.encoding import force_bytes
from django.utils.http import urlsafe_base64_encode

from apps.common.storage import upload_public_object, validate_image_upload


def build_reset_link(user):
    """Membangun tautan halaman web reset kata sandi pada server publik SIGAP."""
    uid = urlsafe_base64_encode(force_bytes(user.pk))
    token = default_token_generator.make_token(user)
    base = settings.PUBLIC_BASE_URL.rstrip("/")
    return f"{base}/reset-password/?uid={uid}&token={token}"


def send_password_reset_email(user):
    """Mengirim email berisi tautan reset kata sandi satu kali pakai."""
    link = build_reset_link(user)
    send_mail(
        subject="Reset kata sandi SIGAP",
        message=(
            f"Halo {user.full_name},\n\n"
            f"Klik tautan berikut untuk mengatur ulang kata sandi:\n{link}\n\n"
            "Abaikan email ini bila Anda tidak meminta reset kata sandi."
        ),
        from_email=None,
        recipient_list=[user.email],
        fail_silently=True,
    )


def upload_avatar(user, uploaded_file):
    """Unggah foto profil ke Neon S3 atau Supabase dan kembalikan URL publiknya."""
    raw_bytes, content_type, ext = validate_image_upload(
        uploaded_file, field_name="photo"
    )
    key = f"avatars/{user.id}-{uuid.uuid4().hex[:8]}.{ext}"
    return upload_public_object(
        s3_bucket=settings.S3_BUCKET_AVATARS,
        supabase_bucket=settings.SUPABASE_BUCKET_AVATARS,
        key=key,
        data=raw_bytes,
        content_type=content_type,
        label="avatar",
    )
