"""Uji konkurensi undangan di PostgreSQL.

TestCase Django membungkus tiap test dalam satu transaksi, sehingga dua request
"bersamaan" di dalamnya sebenarnya serial. File ini memakai ``TransactionTestCase``
agar commit benar-benar terjadi, dan memakai koneksi berbeda per thread untuk
memicu race condition sungguhan.

Jalankan dengan PostgreSQL terisolasi, bukan SQLite:

    TEST_DB_NAME=sigap_test \
    DATABASE_URL=postgresql://postgres@127.0.0.1:5433/sigap \
    ./server-django/bin/python manage.py test apps.family.tests.test_invitation_concurrency
"""

import threading
import unittest
from datetime import timedelta

from django.db import close_old_connections, connection
from django.test import TransactionTestCase
from django.utils import timezone
from rest_framework.test import APIClient

from apps.accounts.models import User
from apps.family.models import FamilyInvitation, FamilyMembership


class InvitationConcurrencyTest(TransactionTestCase):
    def setUp(self):
        self.admin = User.objects.create_user(
            email="rani@example.com", full_name="Rani", password="SandiSigap2026"
        )
        self.target = User.objects.create_user(
            email="dika@example.com", full_name="Dika", password="SandiSigap2026"
        )
        client = APIClient()
        client.force_authenticate(self.admin)
        response = client.post("/api/family/groups/", {"name": "Keluarga Rani"})
        self.assertEqual(response.status_code, 201, response.content)
        self.group_id = response.json()["data"]["id"]

    def _run_parallel(self, jobs):
        """Jalankan ``(key, user, callable)`` pada thread terpisah, mulai serempak.

        Koneksi lama ditutup lebih dulu: setiap thread wajib punya koneksi DB
        sendiri, karena PostgreSQL mengunci baris per koneksi.
        """
        results = {}
        barrier = threading.Barrier(len(jobs))

        def worker(key, user, call):
            close_old_connections()
            client = APIClient()
            client.force_authenticate(user)
            barrier.wait(timeout=10)
            try:
                results[key] = call(client)
            finally:
                close_old_connections()

        threads = [threading.Thread(target=worker, args=job) for job in jobs]
        for thread in threads:
            thread.start()
        for thread in threads:
            thread.join(timeout=30)
        return results

    def _invite(self, client):
        return client.post(
            f"/api/family/groups/{self.group_id}/invitations/",
            {"user_id": str(self.target.pk)},
            format="json",
        ).status_code

    @unittest.skipUnless(
        connection.vendor == "postgresql",
        "Uji race condition butuh PostgreSQL; SQLite mengunci seluruh DB.",
    )
    def test_dua_permintaan_undang_bersamaan_hanya_menyisakan_satu_pending(self):
        results = self._run_parallel(
            [
                ("a", self.admin, self._invite),
                ("b", self.admin, self._invite),
            ]
        )

        self.assertEqual(sorted(results.values()), [201, 400], results)
        self.assertEqual(
            FamilyInvitation.objects.filter(
                family_group_id=self.group_id,
                invited_user=self.target,
                status=FamilyInvitation.Status.PENDING,
            ).count(),
            1,
        )

    def test_terima_dan_batal_bersamaan_menghasilkan_satu_hasil_konsisten(self):
        client = APIClient()
        client.force_authenticate(self.admin)
        invitation_id = client.post(
            f"/api/family/groups/{self.group_id}/invitations/",
            {"user_id": str(self.target.pk)},
            format="json",
        ).json()["data"]["id"]

        def accept(c):
            return c.post(
                f"/api/family/invitations/{invitation_id}/respond/",
                {"action": "accept"},
                format="json",
            ).status_code

        def cancel(c):
            return c.delete(
                f"/api/family/groups/{self.group_id}/invitations/{invitation_id}/"
            ).status_code

        outcome = self._run_parallel(
            [("accept", self.target, accept), ("cancel", self.admin, cancel)]
        )

        invitation = FamilyInvitation.objects.get(pk=invitation_id)
        member_exists = FamilyMembership.objects.filter(
            family_group_id=self.group_id, user=self.target
        ).exists()

        # Satu pihak menang; hasil akhir harus konsisten dengan keanggotaan.
        if invitation.status == FamilyInvitation.Status.ACCEPTED:
            self.assertTrue(member_exists, outcome)
        else:
            self.assertEqual(invitation.status, FamilyInvitation.Status.CANCELLED, outcome)
            self.assertFalse(member_exists, outcome)

    def test_undangan_lewat_waktu_tidak_menghalangi_undangan_baru(self):
        client = APIClient()
        client.force_authenticate(self.admin)
        first = client.post(
            f"/api/family/groups/{self.group_id}/invitations/",
            {"user_id": str(self.target.pk)},
            format="json",
        ).json()["data"]["id"]
        FamilyInvitation.objects.filter(pk=first).update(
            expires_at=timezone.now() - timedelta(minutes=1)
        )

        # Endpoint undang menandai yang kedaluwarsa, lalu membuat yang baru.
        response = client.post(
            f"/api/family/groups/{self.group_id}/invitations/",
            {"user_id": str(self.target.pk)},
            format="json",
        )
        self.assertEqual(response.status_code, 201, response.content)
        self.assertEqual(
            FamilyInvitation.objects.get(pk=first).status,
            FamilyInvitation.Status.EXPIRED,
        )
