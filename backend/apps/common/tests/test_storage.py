"""Pengujian helper storage S3-compatible (Neon) dan fallback Supabase."""

import hashlib
from datetime import UTC, datetime
from unittest.mock import Mock, patch

import requests
from django.contrib.auth import get_user_model
from django.core.files.uploadedfile import SimpleUploadedFile
from django.test import TestCase, override_settings
from rest_framework.exceptions import ValidationError

from apps.accounts.services import upload_avatar
from apps.common.storage import sign_s3_put, upload_public_object

User = get_user_model()


class StorageHelperTests(TestCase):
    """Validasi penandatanganan AWS SigV4 path-style dan jalur upload objek."""

    def test_sign_s3_put_membangun_url_path_style_dan_header_sigv4(self):
        """sign_s3_put menghasilkan URL path-style dan header AWS4-HMAC-SHA256."""
        payload = b"\xff\xd8\xff\xe0test"
        fixed_now = datetime(2026, 12, 15, 16, 0, 0, tzinfo=UTC)
        url, headers = sign_s3_put(
            endpoint_url="https://br-demo.storage.c-4.ap-southeast-1.aws.neon.tech/",
            bucket="damage-reports",
            key="damage/1/abc.jpg",
            data=payload,
            content_type="image/jpeg",
            region="ap-southeast-1",
            access_key="ak-demo",
            secret_key="sk-demo",
            now=fixed_now,
        )

        self.assertEqual(
            url,
            "https://br-demo.storage.c-4.ap-southeast-1.aws.neon.tech/damage-reports/damage/1/abc.jpg",
        )
        self.assertEqual(
            headers["x-amz-content-sha256"],
            hashlib.sha256(payload).hexdigest(),
        )
        self.assertEqual(headers["x-amz-date"], "20261215T160000Z")
        self.assertIn(
            "AWS4-HMAC-SHA256 Credential=ak-demo/20261215/ap-southeast-1/s3/aws4_request,",
            headers["Authorization"],
        )
        self.assertIn(
            "SignedHeaders=content-type;host;x-amz-content-sha256;x-amz-date,",
            headers["Authorization"],
        )

    @override_settings(
        AWS_ENDPOINT_URL_S3="https://br-demo.storage.c-4.ap-southeast-1.aws.neon.tech",
        AWS_ACCESS_KEY_ID="ak-demo",
        AWS_SECRET_ACCESS_KEY="sk-demo",
        AWS_REGION="ap-southeast-1",
        SUPABASE_URL="https://demo.supabase.co",
        SUPABASE_SERVICE_KEY="svc-key",
    )
    def test_s3_diprioritaskan_atas_supabase_bila_keduanya_aktif(self):
        """Bila env S3 dan Supabase sama-sama terisi, upload memakai S3."""
        with (
            patch(
                "apps.common.storage.requests.put",
                return_value=Mock(status_code=200, text=""),
            ) as mock_put,
            patch("apps.common.storage.requests.post") as mock_post,
        ):
            url = upload_public_object(
                s3_bucket="sigap",
                supabase_bucket="damage-reports",
                key="damage/1/foto.jpg",
                data=b"\xff\xd8\xff\xe0abc",
                content_type="image/jpeg",
            )

        mock_put.assert_called_once()
        mock_post.assert_not_called()
        self.assertEqual(
            url,
            "https://br-demo.storage.c-4.ap-southeast-1.aws.neon.tech/sigap/damage/1/foto.jpg",
        )

    @override_settings(
        AWS_ENDPOINT_URL_S3="https://br-demo.storage.c-4.ap-southeast-1.aws.neon.tech",
        AWS_ACCESS_KEY_ID="ak-demo",
        AWS_SECRET_ACCESS_KEY="sk-demo",
        AWS_REGION="ap-southeast-1",
        SUPABASE_URL="",
        SUPABASE_SERVICE_KEY="",
    )
    def test_s3_error_403_dan_network_exception_ditangani_aman(self):
        """Status >= 400 atau RequestException melempar ValidationError ramah."""
        with patch(
            "apps.common.storage.requests.put",
            return_value=Mock(status_code=403, text="AccessDenied"),
        ):
            with self.assertRaises(ValidationError):
                upload_public_object(
                    s3_bucket="sigap",
                    supabase_bucket="damage-reports",
                    key="damage/1/foto.jpg",
                    data=b"\xff\xd8\xff\xe0abc",
                    content_type="image/jpeg",
                )

        with patch(
            "apps.common.storage.requests.put",
            side_effect=requests.Timeout("timeout"),
        ):
            with self.assertRaises(ValidationError):
                upload_public_object(
                    s3_bucket="sigap",
                    supabase_bucket="damage-reports",
                    key="damage/1/foto.jpg",
                    data=b"\xff\xd8\xff\xe0abc",
                    content_type="image/jpeg",
                )

    @override_settings(
        AWS_ENDPOINT_URL_S3="https://br-demo.storage.c-4.ap-southeast-1.aws.neon.tech",
        AWS_ACCESS_KEY_ID="ak-demo",
        AWS_SECRET_ACCESS_KEY="sk-demo",
        AWS_REGION="ap-southeast-1",
        S3_BUCKET_AVATARS="avatars",
        SUPABASE_URL="",
        SUPABASE_SERVICE_KEY="",
    )
    def test_upload_avatar_validasi_magic_bytes_dan_kembali_url_s3(self):
        """upload_avatar menolak magic bytes palsu dan menyimpan PNG valid ke S3."""
        user = User.objects.create_user(
            email="avatar@sigap.test", password="Password123!", full_name="Avatar User"
        )
        fake = SimpleUploadedFile("bad.png", b"not-png", content_type="image/png")
        with self.assertRaises(ValidationError):
            upload_avatar(user, fake)

        valid = SimpleUploadedFile(
            "ok.png", b"\x89PNG\r\n\x1a\n" + b"\x00" * 16, content_type="image/png"
        )
        with patch(
            "apps.common.storage.requests.put",
            return_value=Mock(status_code=200, text=""),
        ) as mock_put:
            url = upload_avatar(user, valid)

        mock_put.assert_called_once()
        self.assertTrue(
            url.startswith(
                f"https://br-demo.storage.c-4.ap-southeast-1.aws.neon.tech/avatars/avatars/{user.id}-"
            ),
            url,
        )
        self.assertTrue(url.endswith(".png"), url)

    def test_sign_s3_put_normalisasi_whitespace_region_aws_prefix_dan_bucket_endpoint(
        self,
    ):
        """Whitespace, prefiks aws- di region, dan suffix bucket pada endpoint tidak merusak URL/SigV4."""
        payload = b"\xff\xd8\xff\xe0test"
        fixed_now = datetime(2026, 12, 15, 16, 0, 0, tzinfo=UTC)
        url, headers = sign_s3_put(
            endpoint_url="  https://br-demo.storage.c-4.ap-southeast-1.aws.neon.tech/avatars/  ",
            bucket=" avatars ",
            key="avatars/1-abc.jpg",
            data=payload,
            content_type="image/jpeg",
            region=" aws-ap-southeast-1 ",
            access_key=" ak-demo ",
            secret_key=" sk-demo ",
            now=fixed_now,
        )

        self.assertEqual(
            url,
            "https://br-demo.storage.c-4.ap-southeast-1.aws.neon.tech/avatars/avatars/1-abc.jpg",
        )
        self.assertIn(
            "AWS4-HMAC-SHA256 Credential=ak-demo/20261215/ap-southeast-1/s3/aws4_request,",
            headers["Authorization"],
        )

    @override_settings(
        AWS_ENDPOINT_URL_S3="https://br-demo.storage.c-4.us-east-2.aws.neon.tech",
        AWS_ACCESS_KEY_ID="ak-demo",
        AWS_SECRET_ACCESS_KEY="sk-demo",
        AWS_REGION="",
        SUPABASE_URL="",
        SUPABASE_SERVICE_KEY="",
    )
    def test_upload_ekstrak_region_neon_otomatis_saat_aws_region_kosong(self):
        """Region otomatis diambil dari host Neon bila AWS_REGION dikosongkan."""
        with patch(
            "apps.common.storage.requests.put",
            return_value=Mock(status_code=200, text=""),
        ) as mock_put:
            upload_public_object(
                s3_bucket="avatars",
                supabase_bucket="avatars",
                key="avatars/1-ok.jpg",
                data=b"\xff\xd8\xff\xe0abc",
                content_type="image/jpeg",
            )

        auth_header = mock_put.call_args.kwargs["headers"]["Authorization"]
        self.assertIn("/us-east-2/s3/aws4_request,", auth_header)
