"""QA undangan keluarga berbasis ID SIGAP + alias pribadi per anggota."""

from datetime import timedelta

from django.test import TestCase
from django.utils import timezone
from rest_framework.test import APIClient

from apps.accounts.models import User
from apps.family.models import FamilyInvitation, FamilyMembership


class FamilyInvitationTest(TestCase):
    """A mengundang ID B; B sendiri yang menerima atau menolak."""

    def setUp(self):
        self.client = APIClient()
        self.admin = User.objects.create_user(
            email="rani@example.com", full_name="Rani", password="SandiSigap2026"
        )
        self.target = User.objects.create_user(
            email="dika@example.com", full_name="Dika", password="SandiSigap2026"
        )
        self.outsider = User.objects.create_user(
            email="orang@example.com", full_name="Orang Lain", password="SandiSigap2026"
        )
        self.client.force_authenticate(self.admin)
        response = self.client.post("/api/family/groups/", {"name": "Keluarga Rani"})
        self.assertEqual(response.status_code, 201, response.content)
        self.group_id = response.json()["data"]["id"]

    def _invite(self, user_id):
        return self.client.post(
            f"/api/family/groups/{self.group_id}/invitations/",
            {"user_id": user_id},
            format="json",
        )

    def test_admin_mengundang_lewat_id(self):
        response = self._invite(str(self.target.pk))
        self.assertEqual(response.status_code, 201, response.content)
        data = response.json()["data"]
        self.assertEqual(data["status"], "pending")
        self.assertEqual(data["invited_user_name"], "Dika")
        # Belum menjadi anggota sebelum dijawab.
        self.assertFalse(
            FamilyMembership.objects.filter(
                family_group_id=self.group_id, user=self.target
            ).exists()
        )

    def test_tidak_bisa_mengundang_diri_sendiri(self):
        self.assertEqual(self._invite(str(self.admin.pk)).status_code, 400)

    def test_undangan_ganda_ditolak(self):
        self.assertEqual(self._invite(str(self.target.pk)).status_code, 201)
        self.assertEqual(self._invite(str(self.target.pk)).status_code, 400)

    def test_id_tidak_terdaftar_ditolak(self):
        response = self._invite("00000000-0000-4000-8000-000000000000")
        self.assertEqual(response.status_code, 400)
        self.assertIn("ID SIGAP", response.json()["errors"]["user_id"][0])

    def test_nonanggota_tidak_boleh_mengundang(self):
        self.client.force_authenticate(self.target)
        response = self._invite(str(self.outsider.pk))
        self.assertIn(response.status_code, {403, 404})

    def test_penerima_melihat_undangan_masuk(self):
        self._invite(str(self.target.pk))
        self.client.force_authenticate(self.target)
        response = self.client.get("/api/family/invitations/")
        self.assertEqual(response.status_code, 200)
        incoming = response.json()["data"]["incoming"]
        self.assertEqual(len(incoming), 1)
        self.assertEqual(incoming[0]["group_name"], "Keluarga Rani")


    def test_penerima_menerima_lalu_menjadi_anggota(self):
        invitation_id = self._invite(str(self.target.pk)).json()["data"]["id"]
        self.client.force_authenticate(self.target)
        response = self.client.post(
            f"/api/family/invitations/{invitation_id}/respond/",
            {"action": "accept"},
            format="json",
        )
        self.assertEqual(response.status_code, 200, response.content)
        membership = FamilyMembership.objects.get(
            family_group_id=self.group_id, user=self.target
        )
        self.assertEqual(membership.status, FamilyMembership.Status.ACTIVE)

    def test_penerima_menolak_tidak_menjadi_anggota(self):
        invitation_id = self._invite(str(self.target.pk)).json()["data"]["id"]
        self.client.force_authenticate(self.target)
        response = self.client.post(
            f"/api/family/invitations/{invitation_id}/respond/",
            {"action": "decline"},
            format="json",
        )
        self.assertEqual(response.status_code, 200)
        self.assertFalse(
            FamilyMembership.objects.filter(
                family_group_id=self.group_id, user=self.target
            ).exists()
        )

    def test_orang_lain_tidak_bisa_menjawab_undangan(self):
        invitation_id = self._invite(str(self.target.pk)).json()["data"]["id"]
        self.client.force_authenticate(self.outsider)
        response = self.client.post(
            f"/api/family/invitations/{invitation_id}/respond/",
            {"action": "accept"},
            format="json",
        )
        self.assertEqual(response.status_code, 404)

    def test_menjawab_dua_kali_menghasilkan_satu_keanggotaan(self):
        invitation_id = self._invite(str(self.target.pk)).json()["data"]["id"]
        self.client.force_authenticate(self.target)
        url = f"/api/family/invitations/{invitation_id}/respond/"
        self.assertEqual(
            self.client.post(url, {"action": "accept"}, format="json").status_code, 200
        )
        self.assertEqual(
            self.client.post(url, {"action": "accept"}, format="json").status_code, 400
        )
        self.assertEqual(
            FamilyMembership.objects.filter(
                family_group_id=self.group_id, user=self.target
            ).count(),
            1,
        )

    def test_admin_membatalkan_undangan(self):
        invitation_id = self._invite(str(self.target.pk)).json()["data"]["id"]
        response = self.client.delete(
            f"/api/family/groups/{self.group_id}/invitations/{invitation_id}/"
        )
        self.assertEqual(response.status_code, 200)
        self.assertEqual(
            FamilyInvitation.objects.get(pk=invitation_id).status,
            FamilyInvitation.Status.CANCELLED,
        )

    def test_undangan_kedaluwarsa_tidak_bisa_diterima(self):
        invitation_id = self._invite(str(self.target.pk)).json()["data"]["id"]
        FamilyInvitation.objects.filter(pk=invitation_id).update(
            expires_at=timezone.now() - timedelta(minutes=1)
        )
        self.client.force_authenticate(self.target)
        response = self.client.post(
            f"/api/family/invitations/{invitation_id}/respond/",
            {"action": "accept"},
            format="json",
        )
        self.assertEqual(response.status_code, 400)
        self.assertFalse(
            FamilyMembership.objects.filter(
                family_group_id=self.group_id, user=self.target
            ).exists()
        )
        # Status kedaluwarsa harus tersimpan, bukan ikut ter-rollback bersama
        # exception penolakan di transaksi yang sama.
        self.assertEqual(
            FamilyInvitation.objects.get(pk=invitation_id).status,
            FamilyInvitation.Status.EXPIRED,
        )

    def test_undangan_kedaluwarsa_tidak_tampil_sebagai_menunggu(self):
        invitation_id = self._invite(str(self.target.pk)).json()["data"]["id"]
        FamilyInvitation.objects.filter(pk=invitation_id).update(
            expires_at=timezone.now() - timedelta(minutes=1)
        )

        self.client.force_authenticate(self.target)
        incoming = self.client.get("/api/family/invitations/").json()["data"]
        self.assertEqual(incoming["incoming"], [])
        self.assertEqual(
            FamilyInvitation.objects.get(pk=invitation_id).status,
            FamilyInvitation.Status.EXPIRED,
        )

        self.client.force_authenticate(self.admin)
        sent = self.client.get("/api/family/invitations/").json()["data"]
        self.assertEqual(sent["sent"], [])

    def test_undangan_kedaluwarsa_tidak_menghalangi_undangan_baru(self):
        first = self._invite(str(self.target.pk)).json()["data"]["id"]
        FamilyInvitation.objects.filter(pk=first).update(
            expires_at=timezone.now() - timedelta(minutes=1)
        )

        response = self._invite(str(self.target.pk))
        self.assertEqual(response.status_code, 201, response.content)
        self.assertNotEqual(response.json()["data"]["id"], first)
        self.assertEqual(
            FamilyInvitation.objects.filter(
                family_group_id=self.group_id,
                invited_user=self.target,
                status=FamilyInvitation.Status.PENDING,
            ).count(),
            1,
        )

    def test_undangan_kedaluwarsa_tidak_bisa_dibatalkan(self):
        invitation_id = self._invite(str(self.target.pk)).json()["data"]["id"]
        FamilyInvitation.objects.filter(pk=invitation_id).update(
            expires_at=timezone.now() - timedelta(minutes=1)
        )
        response = self.client.delete(
            f"/api/family/groups/{self.group_id}/invitations/{invitation_id}/"
        )
        self.assertEqual(response.status_code, 404)
        self.assertEqual(
            FamilyInvitation.objects.get(pk=invitation_id).status,
            FamilyInvitation.Status.EXPIRED,
        )


class MemberAliasTest(TestCase):
    """Alias pribadi: masing-masing anggota menamai anggota lain menurut dirinya."""

    def setUp(self):
        self.client = APIClient()
        self.rani = User.objects.create_user(
            email="rani@example.com", full_name="Rani", password="SandiSigap2026"
        )
        self.dika = User.objects.create_user(
            email="dika@example.com", full_name="Dika", password="SandiSigap2026"
        )
        self.client.force_authenticate(self.rani)
        self.group_id = self.client.post(
            "/api/family/groups/", {"name": "Keluarga"}
        ).json()["data"]["id"]
        invitation_id = self.client.post(
            f"/api/family/groups/{self.group_id}/invitations/",
            {"user_id": str(self.dika.pk)},
            format="json",
        ).json()["data"]["id"]
        self.client.force_authenticate(self.dika)
        self.client.post(
            f"/api/family/invitations/{invitation_id}/respond/",
            {"action": "accept"},
            format="json",
        )

    def _set_alias(self, owner, target, alias):
        self.client.force_authenticate(owner)
        return self.client.put(
            f"/api/family/groups/{self.group_id}/alias/{target.pk}/",
            {"alias": alias},
            format="json",
        )

    def _member_names(self, viewer):
        self.client.force_authenticate(viewer)
        response = self.client.get(f"/api/family/groups/{self.group_id}/members/")
        self.assertEqual(response.status_code, 200)
        return {
            m["user_id"]: m["display_name"] for m in response.json()["data"]["members"]
        }

    def test_alias_hanya_berlaku_bagi_pemiliknya(self):
        self.assertEqual(self._set_alias(self.rani, self.dika, "Adik").status_code, 200)
        # Rani memanggil Dika "Adik"...
        self.assertEqual(self._member_names(self.rani)[str(self.dika.pk)], "Adik")
        # ...tetapi Dika tetap melihat nama akun Rani, bukan alias milik Rani.
        self.assertEqual(self._member_names(self.dika)[str(self.rani.pk)], "Rani")

    def test_alias_dua_arah_berbeda(self):
        self._set_alias(self.rani, self.dika, "Adik")
        self._set_alias(self.dika, self.rani, "Kakak")
        self.assertEqual(self._member_names(self.rani)[str(self.dika.pk)], "Adik")
        self.assertEqual(self._member_names(self.dika)[str(self.rani.pk)], "Kakak")

    def test_alias_kosong_menghapus(self):
        self._set_alias(self.rani, self.dika, "Adik")
        self.assertEqual(self._set_alias(self.rani, self.dika, "").status_code, 200)
        self.assertEqual(self._member_names(self.rani)[str(self.dika.pk)], "Dika")

    def test_tidak_bisa_alias_diri_sendiri(self):
        self.assertEqual(self._set_alias(self.rani, self.rani, "Saya").status_code, 400)

    def test_nonanggota_tidak_bisa_memberi_alias(self):
        outsider = User.objects.create_user(
            email="luar@example.com", full_name="Luar", password="SandiSigap2026"
        )
        self.assertEqual(self._set_alias(outsider, self.dika, "X").status_code, 403)
