"""Pengujian halaman legal publik (/privacy/, /terms/, /account-deletion/)."""

from django.test import TestCase, override_settings


class LegalPagesTest(TestCase):
    def test_ketiga_halaman_200_dan_memuat_kontak(self):
        with override_settings(LEGAL_CONTACT_EMAIL="kontak@example.com"):
            for url in ("/privacy/", "/terms/", "/account-deletion/"):
                response = self.client.get(url)
                self.assertEqual(response.status_code, 200, url)
                self.assertContains(response, "mailto:kontak@example.com")

    def test_privasi_menyebut_data_dan_suar_sos(self):
        response = self.client.get("/privacy/")
        for text in ("Nama, email", "Lokasi saat melapor", "Suar SOS Darurat", "Firebase"):
            self.assertContains(response, text)

    def test_hapus_akun_menjelaskan_langkah_dan_data_tersisa(self):
        response = self.client.get("/account-deletion/")
        for text in ("Hapus akun", "Tanpa aplikasi", "Data yang tetap disimpan"):
            self.assertContains(response, text)
