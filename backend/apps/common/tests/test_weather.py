from datetime import datetime
from unittest import TestCase

from apps.common.weather import ADM4, WIB, current_forecast


class WeatherTest(TestCase):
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
