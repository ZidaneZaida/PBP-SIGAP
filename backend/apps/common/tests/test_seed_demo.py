"""Tes pembuatan akun demo lewat seed_demo --with-demo-users."""

from django.core.management import call_command
from django.core.management.base import CommandError
from django.test import TestCase

from apps.accounts.models import User


class SeedDemoUsersTest(TestCase):
    def test_default_tidak_membuat_akun_demo(self):
        call_command("seed_demo")
        self.assertFalse(User.objects.filter(email="warga@sigap.id").exists())

    def test_flag_tanpa_sandi_kuat_ditolak(self):
        """Lewat CLI, ``--with-demo-users`` tanpa ``--demo-password`` ditolak.

        Django meneruskan argumen keyword ``with_demo_users=True`` sebagai
        ``--with-demo-users`` ke parser, sedangkan ``demo_password`` tidak ikut
        sehingga nilainya kosong dan harus memicu CommandError.
        """
        with self.assertRaises(CommandError):
            call_command("seed_demo", with_demo_users=True)

    def test_flags_demo_bisa_dipakai_lewat_cli(self):
        # Jalur CLI nyata: parser menerima --with-demo-users & --demo-password.
        with self.assertRaises(CommandError):
            call_command("seed_demo", "--with-demo-users", "--demo-password", "pendek")

    def test_flag_dengan_sandi_kuat_membuat_dua_akun(self):
        call_command(
            "seed_demo",
            "--with-demo-users",
            "--demo-password",
            "SandiPameran-2026-xyz",
        )
        self.assertTrue(User.objects.filter(email="warga@sigap.id").exists())
        officer = User.objects.get(email="petugas@sigap.id")
        self.assertTrue(officer.check_password("SandiPameran-2026-xyz"))
