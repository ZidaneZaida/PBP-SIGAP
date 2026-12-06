from django.core.cache import cache
from django.test import TestCase
from rest_framework.test import APIClient

from apps.accounts.models import User


class AuthFlowTest(TestCase):
    def setUp(self):
        cache.clear()
        self.client = APIClient()

    def _register(self, email="warga@example.com", password="SandiSigap2026"):
        return self.client.post(
            "/api/auth/register/",
            {
                "email": email,
                "full_name": "Budi Santoso",
                "password": password,
                "password_confirm": password,
            },
            format="json",
        )

    def test_register_membuat_profil_dan_token(self):
        response = self._register()
        self.assertEqual(response.status_code, 201, response.content)
        body = response.json()
        self.assertEqual(body["status"], "success")
        self.assertIn("access", body["data"]["tokens"])
        self.assertEqual(body["data"]["user"]["role"], "citizen")

        user = User.objects.get(email="warga@example.com")
        self.assertTrue(hasattr(user, "profile"))
        self.assertNotEqual(user.password, "SandiSigap2026")

    def test_email_duplikat_ditolak(self):
        self._register()
        response = self._register()
        self.assertEqual(response.status_code, 400)
        self.assertEqual(response.json()["code"], "VALIDATION_ERROR")

    def test_konfirmasi_password_beda_ditolak(self):
        response = self.client.post(
            "/api/auth/register/",
            {
                "email": "lain@example.com",
                "full_name": "Siti",
                "password": "SandiSigap2026",
                "password_confirm": "Password124",
            },
            format="json",
        )
        self.assertEqual(response.status_code, 400)

    def test_password_lemah_ditolak(self):
        response = self._register(password="password")
        self.assertEqual(response.status_code, 400)

    def test_login_me_dan_logout(self):
        self._register()
        login = self.client.post(
            "/api/auth/login/",
            {"email": "warga@example.com", "password": "SandiSigap2026"},
            format="json",
        )
        self.assertEqual(login.status_code, 200, login.content)
        tokens = login.json()["data"]["tokens"]

        self.client.credentials(HTTP_AUTHORIZATION=f"Bearer {tokens['access']}")
        me = self.client.get("/api/me/")
        self.assertEqual(me.status_code, 200)
        self.assertEqual(me.json()["data"]["email"], "warga@example.com")

        logout = self.client.post(
            "/api/auth/logout/", {"refresh": tokens["refresh"]}, format="json"
        )
        self.assertEqual(logout.status_code, 200)

    def test_login_password_salah_ditolak(self):
        self._register()
        response = self.client.post(
            "/api/auth/login/",
            {"email": "warga@example.com", "password": "SalahBanget1"},
            format="json",
        )
        self.assertEqual(response.status_code, 401)

    def test_me_tanpa_token_401(self):
        self.assertEqual(self.client.get("/api/me/").status_code, 401)

    def test_patch_me_dan_preferensi(self):
        self._register()
        login = self.client.post(
            "/api/auth/login/",
            {"email": "warga@example.com", "password": "SandiSigap2026"},
            format="json",
        )
        access = login.json()["data"]["tokens"]["access"]
        self.client.credentials(HTTP_AUTHORIZATION=f"Bearer {access}")

        patch = self.client.patch(
            "/api/me/",
            {"full_name": "Budi Baru", "profile": {"phone": "08123456789"}},
            format="json",
        )
        self.assertEqual(patch.status_code, 200, patch.content)
        self.assertEqual(patch.json()["data"]["full_name"], "Budi Baru")

        pref = self.client.patch(
            "/api/me/preferences/", {"news_enabled": False}, format="json"
        )
        self.assertEqual(pref.status_code, 200)
        self.assertFalse(pref.json()["data"]["news_enabled"])
        url = "/api/me/preferences/"
        self.assertEqual(pref.json()["data"]["location_method"], "ask")
        for method in ("gps", "manual", "ask"):
            self.assertEqual(self.client.patch(url, {"location_method": method}).status_code, 200)
            self.assertEqual(self.client.get(url).json()["data"]["location_method"], method)
        self.assertEqual(self.client.patch(url, {"location_method": "track"}).status_code, 400)

    def test_ubah_kata_sandi_cabut_sesi_lama_dan_terbitkan_token_baru(self):
        self._register(email="sandi@example.com")
        login = self.client.post(
            "/api/auth/login/",
            {"email": "sandi@example.com", "password": "SandiSigap2026"},
            format="json",
        )
        tokens = login.json()["data"]["tokens"]
        self.client.credentials(HTTP_AUTHORIZATION=f"Bearer {tokens['access']}")

        bad = self.client.post(
            "/api/auth/password/change/",
            {"old_password": "SalahBanget1", "new_password": "SandiBaru2026!"},
            format="json",
        )
        self.assertEqual(bad.status_code, 400)

        res = self.client.post(
            "/api/auth/password/change/",
            {"old_password": "SandiSigap2026", "new_password": "SandiBaru2026!"},
            format="json",
        )
        self.assertEqual(res.status_code, 200, res.content)
        new_tokens = res.json()["data"]["tokens"]
        self.assertIn("access", new_tokens)
        self.assertIn("refresh", new_tokens)

        self.client.credentials()
        self.assertEqual(
            self.client.post(
                "/api/auth/token/refresh/",
                {"refresh": tokens["refresh"]},
                format="json",
            ).status_code,
            401,
        )
        self.assertEqual(
            self.client.post(
                "/api/auth/token/refresh/",
                {"refresh": new_tokens["refresh"]},
                format="json",
            ).status_code,
            200,
        )

    def test_hapus_akun_wajib_sandi_dan_bersihkan_grup_keluarga(self):
        from apps.family.models import FamilyGroup, FamilyMembership

        self._register(email="hapus@example.com")
        self._register(email="anggota@example.com")
        owner = User.objects.get(email="hapus@example.com")
        member = User.objects.get(email="anggota@example.com")

        solo_group = FamilyGroup.objects.create(name="Grup Solo", created_by=owner)
        FamilyMembership.objects.create(
            family_group=solo_group,
            user=owner,
            is_group_admin=True,
            status=FamilyMembership.Status.ACTIVE,
        )
        shared_group = FamilyGroup.objects.create(name="Grup Bersama", created_by=owner)
        FamilyMembership.objects.create(
            family_group=shared_group,
            user=owner,
            is_group_admin=True,
            status=FamilyMembership.Status.ACTIVE,
        )
        FamilyMembership.objects.create(
            family_group=shared_group,
            user=member,
            is_group_admin=False,
            status=FamilyMembership.Status.ACTIVE,
        )

        login = self.client.post(
            "/api/auth/login/",
            {"email": "hapus@example.com", "password": "SandiSigap2026"},
            format="json",
        )
        tokens = login.json()["data"]["tokens"]
        self.client.credentials(HTTP_AUTHORIZATION=f"Bearer {tokens['access']}")

        self.assertEqual(self.client.delete("/api/me/", {}, format="json").status_code, 400)
        self.assertEqual(
            self.client.delete(
                "/api/me/", {"password": "SalahPassword1"}, format="json"
            ).status_code,
            400,
        )
        owner.refresh_from_db()
        self.assertTrue(owner.is_active)

        ok_res = self.client.delete(
            "/api/me/", {"password": "SandiSigap2026"}, format="json"
        )
        self.assertEqual(ok_res.status_code, 200, ok_res.content)

        owner.refresh_from_db()
        self.assertFalse(owner.is_active)
        self.assertTrue(owner.email.endswith("@sigap.invalid"))

        # Grup solo terhapus, grup bersama mempromosikan anggota aktif jadi admin.
        self.assertFalse(FamilyGroup.objects.filter(pk=solo_group.pk).exists())
        member_ship = FamilyMembership.objects.get(
            family_group=shared_group, user=member
        )
        self.assertTrue(member_ship.is_group_admin)

        # Refresh token lama diblacklist dan login ulang dengan email lama ditolak.
        self.client.credentials()
        self.assertEqual(
            self.client.post(
                "/api/auth/token/refresh/",
                {"refresh": tokens["refresh"]},
                format="json",
            ).status_code,
            401,
        )
        self.assertEqual(
            self.client.post(
                "/api/auth/login/",
                {"email": "hapus@example.com", "password": "SandiSigap2026"},
                format="json",
            ).status_code,
            401,
        )
