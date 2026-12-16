from datetime import datetime
from unittest.mock import Mock, patch

from django.core.cache import cache
from django.test import TestCase
from rest_framework.test import APIClient

from apps.common.weather import ADM4, WIB, current_forecast, resolve_adm4


class WeatherTest(TestCase):
    def setUp(self):
        cache.clear()
        self.client = APIClient()

    def test_slot_cannot_cross_local_midnight(self):
        row = {
            "datetime": "2026-12-04T16:00:00Z",
            "t": 27,
            "hu": 85,
            "ws": 2,
            "weather_desc": "Berawan",
        }
        payload = {"lokasi": {"adm4": ADM4, "desa": "Flamboyan Baru"}, "data": [{"cuaca": [[row]]}]}
        self.assertEqual(
            current_forecast(payload, datetime(2026, 12, 4, 23, 30, tzinfo=WIB))["temperature"], 27
        )
        with self.assertRaises(ValueError):
            current_forecast(payload, datetime(2026, 12, 5, 0, 0, tzinfo=WIB))

    def test_early_morning_uses_upcoming_same_day_slot(self):
        """Antara 00:00-00:59 WIB memakai slot pertama hari sama (01:00 WIB)."""
        row = {
            "datetime": "2026-12-15T18:00:00Z",
            "t": 26,
            "hu": 88,
            "ws": 4,
            "weather_desc": "Berawan",
        }
        payload = {
            "lokasi": {"adm4": ADM4, "desa": "Flamboyan Baru"},
            "data": [{"cuaca": [[row]]}],
        }
        result = current_forecast(payload, datetime(2026, 12, 16, 0, 53, tzinfo=WIB))
        self.assertEqual(result["temperature"], 26)
        self.assertEqual(result["description"], "Berawan")

    def test_resolve_adm4_memetakan_koordinat_kecamatan_padang_dan_default(self):
        """resolve_adm4 memilih kecamatan terdekat di Padang dan fallback ke ADM4 default."""
        self.assertEqual(resolve_adm4(), ADM4)
        self.assertEqual(resolve_adm4(lat=-0.79, lon=100.40), "13.71.11.1001")  # Koto Tangah
        self.assertEqual(resolve_adm4(lat=-0.89, lon=100.50), "13.71.08.1001")  # Pauh
        self.assertEqual(resolve_adm4(lat=-0.897, lon=100.352), "13.71.04.1001")  # Padang Utara

    def test_weather_view_menerima_koordinat_dan_adm4_serta_tolak_input_ilegal(self):
        """GET /api/weather/ meneruskan adm4 sesuai koordinat/param dan menolak input tak valid."""
        now_wib = datetime(2026, 12, 16, 10, 0, tzinfo=WIB)
        mock_payload = {
            "lokasi": {
                "adm4": "13.71.11.1001",
                "desa": "Balai Gadang",
                "kecamatan": "Koto Tangah",
            },
            "data": [
                {
                    "cuaca": [
                        [
                            {
                                "datetime": "2026-12-16T02:00:00Z",
                                "t": 29,
                                "hu": 76,
                                "ws": 8,
                                "weather_desc": "Cerah Berawan",
                            }
                        ]
                    ]
                }
            ],
        }
        mock_resp = Mock()
        mock_resp.raise_for_status = Mock()
        mock_resp.json.return_value = mock_payload

        with (
            patch("apps.common.weather.timezone.now", return_value=now_wib),
            patch("apps.common.weather.requests.get", return_value=mock_resp) as mock_get,
        ):
            res = self.client.get("/api/weather/?lat=-0.79&lon=100.40")

        self.assertEqual(res.status_code, 200)
        self.assertEqual(mock_get.call_args.kwargs["params"]["adm4"], "13.71.11.1001")
        data = res.json()["data"]
        self.assertEqual(data["area"], "Balai Gadang")
        self.assertEqual(data["kecamatan"], "Koto Tangah")
        self.assertEqual(data["adm4"], "13.71.11.1001")

        # Parameter adm4 valid langsung diterima
        with (
            patch("apps.common.weather.timezone.now", return_value=now_wib),
            patch("apps.common.weather.requests.get", return_value=mock_resp),
        ):
            res_adm = self.client.get("/api/weather/?adm4=13.71.11.1001")
        self.assertEqual(res_adm.status_code, 200)

        # Input tidak dikenal atau lat tanpa lon ditolak 400
        self.assertEqual(self.client.get("/api/weather/?adm4=99.99.99.9999").status_code, 400)
        self.assertEqual(self.client.get("/api/weather/?lat=abc&lon=100.4").status_code, 400)
        self.assertEqual(self.client.get("/api/weather/?lat=-0.9").status_code, 400)
