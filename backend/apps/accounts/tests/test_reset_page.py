"""Pengujian halaman web reset kata sandi (/reset-password/) dan pencabutan sesi."""

from django.contrib.auth.tokens import default_token_generator
from django.core.cache import cache
from django.test import TestCase, override_settings
from django.utils.encoding import force_bytes
from django.utils.http import urlsafe_base64_encode
from rest_framework.test import APIClient

from apps.accounts.models import User
from apps.accounts.services import build_reset_link


class PasswordResetPageTest(TestCase):
    """Memastikan alur /reset-password/ aman, tervalidasi, dan mencabut token lama."""

    def setUp(self):
        cache.clear()
        self.user = User.objects.create_user(
            email="reset@example.com",
            full_name="Warga Reset",
            password="SandiLama2026!",
        )
        self.uid = urlsafe_base64_encode(force_bytes(self.user.pk))
        self.token = default_token_generator.make_token(self.user)

    @override_settings(PUBLIC_BASE_URL="https://pbp-sigap.vercel.app/")
    def test_build_reset_link_memakai_public_base_url(self):
        link = build_reset_link(self.user)
        self.assertTrue(
            link.startswith("https://pbp-sigap.vercel.app/reset-password/?uid=")
        )
        self.assertIn("&token=", link)

    def test_get_valid_tampilkan_form_dan_header_keamanan(self):
        response = self.client.get(
            f"/reset-password/?uid={self.uid}&token={self.token}"
        )
        self.assertEqual(response.status_code, 200)
        self.assertContains(response, 'name="new_password"')
        self.assertEqual(response.headers.get("Cache-Control"), "no-store")
        self.assertEqual(response.headers.get("Referrer-Policy"), "no-referrer")

    def test_get_tanpa_parameter_atau_token_salah_400(self):
        empty_res = self.client.get("/reset-password/")
        self.assertEqual(empty_res.status_code, 400)
        self.assertEqual(empty_res.headers.get("Cache-Control"), "no-store")
        self.assertEqual(empty_res.headers.get("Referrer-Policy"), "no-referrer")

        bad_res = self.client.get(f"/reset-password/?uid={self.uid}&token=palsu")
        self.assertEqual(bad_res.status_code, 400)
        self.assertContains(bad_res, "Tautan Tidak Valid", status_code=400)

    def test_post_konfirmasi_berbeda_menolak_dan_mempertahankan_sandi(self):
        response = self.client.post(
            "/reset-password/",
            {
                "uid": self.uid,
                "token": self.token,
                "new_password": "SandiBaru2026!",
                "new_password_confirm": "SandiBeda2026!",
            },
        )
        self.assertEqual(response.status_code, 400)
        self.assertContains(
            response, "Konfirmasi kata sandi tidak sama.", status_code=400
        )
        self.user.refresh_from_db()
        self.assertTrue(self.user.check_password("SandiLama2026!"))

    def test_post_valid_ubah_sandi_cabut_refresh_token_dan_tolak_replay(self):
        api = APIClient()
        login_res = api.post(
            "/api/auth/login/",
            {"email": "reset@example.com", "password": "SandiLama2026!"},
            format="json",
        )
        self.assertEqual(login_res.status_code, 200)
        old_refresh = login_res.json()["data"]["tokens"]["refresh"]

        post_res = self.client.post(
            "/reset-password/",
            {
                "uid": self.uid,
                "token": self.token,
                "new_password": "SandiBaru2026!",
                "new_password_confirm": "SandiBaru2026!",
            },
        )
        self.assertEqual(post_res.status_code, 200)
        self.assertContains(post_res, "Kata Sandi Diperbarui")
        self.assertEqual(post_res.headers.get("Cache-Control"), "no-store")

        self.user.refresh_from_db()
        self.assertTrue(self.user.check_password("SandiBaru2026!"))

        refresh_res = api.post(
            "/api/auth/token/refresh/",
            {"refresh": old_refresh},
            format="json",
        )
        self.assertEqual(refresh_res.status_code, 401)

        replay_res = self.client.post(
            "/reset-password/",
            {
                "uid": self.uid,
                "token": self.token,
                "new_password": "SandiLain2026!",
                "new_password_confirm": "SandiLain2026!",
            },
        )
        self.assertEqual(replay_res.status_code, 400)

