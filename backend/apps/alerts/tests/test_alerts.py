from datetime import timedelta
from unittest.mock import patch

from django.core.cache import cache
from django.test import TestCase
from django.utils import timezone
from rest_framework.test import APIClient

from apps.accounts.models import User
from apps.alerts.models import Alert
from apps.alerts.services import latest_active_alert

BMKG_PAYLOAD = {
    "Infogempa": {
        "gempa": [
            {
                "Tanggal": "01 Nov 2026",
                "Jam": "12:38:59 WIB",
                "DateTime": "2026-11-01T05:38:59+00:00",
                "Coordinates": "-0.95,100.35",
                "Magnitude": "5.8",
                "Kedalaman": "10 km",
                "Wilayah": "24 km Barat Daya Kota Padang",
                "Potensi": "Tidak berpotensi tsunami",
                "Dirasakan": "III-IV Padang",
            },
            {
                "Tanggal": "01 Nov 2026",
                "Jam": "10:00:00 WIB",
                "DateTime": "2026-11-01T03:00:00+00:00",
                "Coordinates": "4.79,96.20",
                "Magnitude": "4.1",
                "Kedalaman": "6 km",
                "Wilayah": "Pidie Jaya, Aceh",
                "Dirasakan": "",
            },
        ]
    }
}


class _FakeResponse:
    def __init__(self, payload):
        self._payload = payload

    def raise_for_status(self):
        return None

    def json(self):
        return self._payload


class AlertSyncTest(TestCase):
    def setUp(self):
        cache.clear()
        self.client = APIClient()

    @patch("apps.alerts.services.requests.get")
    def test_gempa_besar_memicu_mode_darurat(self, mock_get):
        mock_get.return_value = _FakeResponse(BMKG_PAYLOAD)
        response = self.client.get("/api/alerts/latest/")
        body = response.json()["data"]
        self.assertTrue(body["is_emergency"])
        self.assertIsNotNone(body["alert"]["expires_at"])

    @patch("apps.alerts.services.requests.get")
    def test_gempa_kecil_tidak_memicu_mode_darurat(self, mock_get):
        payload = {
            "Infogempa": {
                "gempa": [
                    {
                        "DateTime": "2026-11-02T05:38:59+00:00",
                        "Coordinates": "-0.95,100.35",
                        "Magnitude": "4.2",
                        "Kedalaman": "10 km",
                        "Wilayah": "Kota Padang",
                        "Dirasakan": "",
                    }
                ]
            }
        }
        mock_get.return_value = _FakeResponse(payload)
        response = self.client.get("/api/alerts/latest/")
        body = response.json()["data"]
        self.assertFalse(body["is_emergency"])
        self.assertIsNone(body["alert"]["expires_at"])

    def test_peringatan_kedaluwarsa_diabaikan(self):
        now = timezone.now()
        Alert.objects.create(
            disaster_type=Alert.DisasterType.FLOOD,
            title="Banjir lama",
            affected_area="Padang",
            status=Alert.Status.ACTIVE,
            published_at=now - timedelta(hours=5),
            expires_at=now - timedelta(hours=1),
        )
        self.assertIsNone(latest_active_alert())

    @patch("apps.alerts.services.requests.get")
    def test_hanya_gempa_dekat_padang_yang_disimpan(self, mock_get):
        mock_get.return_value = _FakeResponse(BMKG_PAYLOAD)

        response = self.client.get("/api/alerts/latest/")
        self.assertEqual(response.status_code, 200, response.content)

        self.assertEqual(Alert.objects.filter(is_from_bmkg=True).count(), 1)
        alert = Alert.objects.first()
        self.assertIsNone(alert.severity)
        self.assertEqual(alert.disaster_type, "earthquake")

        body = response.json()["data"]
        self.assertIsNotNone(body["alert"])

    @patch("apps.alerts.services.requests.get")
    def test_request_kedua_memakai_cache(self, mock_get):
        mock_get.return_value = _FakeResponse(BMKG_PAYLOAD)
        self.client.get("/api/alerts/latest/")
        self.client.get("/api/alerts/latest/")
        self.assertEqual(mock_get.call_count, 1)

    @patch("apps.alerts.services.requests.get")
    def test_bmkg_error_tidak_menggagalkan_request(self, mock_get):
        import requests

        mock_get.side_effect = requests.RequestException("timeout")
        response = self.client.get("/api/alerts/latest/")
        self.assertEqual(response.status_code, 200)
        self.assertIsNone(response.json()["data"]["alert"])


class AlertPermissionTest(TestCase):
    def setUp(self):
        self.client = APIClient()
        self.citizen = User.objects.create_user(
            email="warga@example.com", password="SandiSigap2026"
        )
        self.officer = User.objects.create_user(
            email="petugas@example.com", password="SandiSigap2026", role="officer"
        )
        self.payload = {
            "disaster_type": "flood",
            "title": "Banjir Alai",
            "description": "Banjir 50 cm di Alai.",
            "severity": "waspada",
            "affected_area": "Alai, Padang Utara",
        }

    def test_warga_tidak_boleh_membuat_alert(self):
        self.client.force_authenticate(self.citizen)
        response = self.client.post("/api/officer/alerts/", self.payload, format="json")
        self.assertEqual(response.status_code, 403)

    def test_officer_dapat_membuat_alert(self):
        self.client.force_authenticate(self.officer)
        response = self.client.post("/api/officer/alerts/", self.payload, format="json")
        self.assertEqual(response.status_code, 201, response.content)
        self.assertEqual(response.json()["data"]["status"], "active")


class AlertHistoryWindowTest(TestCase):
    """Jendela riwayat `days` untuk tab Peringatan (target 30 hari)."""

    def setUp(self):
        self.client = APIClient()
        now = timezone.now()
        self.recent = self._alert("Gempa baru", now - timedelta(days=3))
        self.old = self._alert("Gempa lama", now - timedelta(days=90))

    def _alert(self, title, published_at):
        return Alert.objects.create(
            disaster_type=Alert.DisasterType.EARTHQUAKE,
            title=title,
            affected_area="Kota Padang",
            published_at=published_at,
            status=Alert.Status.EXPIRED,
        )

    def _titles(self, response):
        return [item["title"] for item in response.json()["results"]]

    def test_days_membatasi_riwayat(self):
        response = self.client.get("/api/alerts/?status=all&days=30")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(self._titles(response), ["Gempa baru"])

    def test_days_tidak_diberikan_mengembalikan_semua(self):
        response = self.client.get("/api/alerts/?status=all")
        self.assertEqual(response.status_code, 200)
        self.assertIn("Gempa lama", self._titles(response))

    def test_days_tidak_valid_diabaikan(self):
        for raw in ("abc", "0", "1000", "-5"):
            response = self.client.get(f"/api/alerts/?status=all&days={raw}")
            self.assertEqual(response.status_code, 200)
            self.assertIn("Gempa lama", self._titles(response), raw)

    def test_riwayat_kosong_bukan_error(self):
        response = self.client.get("/api/alerts/?status=all&days=1")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()["results"], [])

    def test_hanya_peringatan_berstatus_masih_berlaku(self):
        Alert.objects.create(
            disaster_type=Alert.DisasterType.EARTHQUAKE,
            title="Gempa aktif",
            affected_area="Kota Padang",
            published_at=timezone.now(),
            status=Alert.Status.ACTIVE,
        )
        response = self.client.get("/api/alerts/?status=active")
        self.assertEqual(self._titles(response), ["Gempa aktif"])
