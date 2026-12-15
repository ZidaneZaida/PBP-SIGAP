"""Tes endpoint sinkronisasi internal BMKG (dipanggil cron eksternal)."""

from unittest.mock import patch

from django.test import TestCase, override_settings
from rest_framework.test import APIClient

from apps.alerts.models import Alert

URL = "/api/internal/sync-bmkg/"
TOKEN = "token-sinkronisasi-uji-yang-panjang-dan-acak"


class InternalSyncTest(TestCase):
    def setUp(self):
        self.client = APIClient()

    @override_settings(INTERNAL_SYNC_TOKEN="")
    def test_tanpa_token_di_env_endpoint_tidak_terlihat(self):
        response = self.client.post(URL)
        self.assertEqual(response.status_code, 404)

    @override_settings(INTERNAL_SYNC_TOKEN=TOKEN)
    def test_token_salah_ditolak(self):
        response = self.client.post(URL, **{"HTTP_X_INTERNAL_TOKEN": "salah"})
        self.assertEqual(response.status_code, 403)

    @override_settings(INTERNAL_SYNC_TOKEN=TOKEN)
    @patch("apps.alerts.services.requests.get")
    def test_sinkronisasi_dan_push_hanya_saat_alert_baru(self, mock_get):
        from apps.alerts.tests.test_alerts import _FakeResponse, make_bmkg_payload

        mock_get.return_value = _FakeResponse(make_bmkg_payload(minutes_ago=10))
        with patch("apps.alerts.views._push_alert", return_value=1) as push:
            first = self.client.post(URL, **{"HTTP_X_INTERNAL_TOKEN": TOKEN})
            self.assertEqual(first.status_code, 200)
            self.assertEqual(first.json()["data"]["emergency_alerts"], 1)
            push.assert_called_once()

            # Panggilan cron berikutnya tidak boleh mengirim push ganda.
            second = self.client.post(URL, **{"HTTP_X_INTERNAL_TOKEN": TOKEN})
            self.assertEqual(second.json()["data"]["created"], 0)
            push.assert_called_once()

        self.assertEqual(Alert.objects.filter(is_from_bmkg=True).count(), 1)
