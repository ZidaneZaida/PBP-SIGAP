from datetime import datetime, timedelta
from zoneinfo import ZoneInfo

import requests
from django.core.cache import cache
from django.utils import timezone
from rest_framework.permissions import AllowAny
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.common.responses import ok

ADM4 = "13.71.03.1001"  # Flamboyan Baru, Padang Barat
WIB = ZoneInfo("Asia/Jakarta")


def _format_row(location, start, row):
    """Susun ringkasan prakiraan cuaca 3-jaman untuk respons Beranda."""
    return {
        "area": location["desa"],
        "time": start.isoformat(),
        "temperature": row["t"],
        "description": row["weather_desc"],
        "humidity": row["hu"],
        "wind": row["ws"],
    }


def current_forecast(payload, now):
    """Ambil slot prakiraan aktif, atau slot terdekat hari ini (mis. 00:00-00:59 WIB)."""
    location = payload["lokasi"]
    if location["adm4"] != ADM4:
        raise ValueError("Wilayah tidak cocok")
    now_wib = now.astimezone(WIB)
    upcoming = None
    for day in payload["data"][0]["cuaca"]:
        for row in day:
            start = datetime.fromisoformat(row["datetime"]).astimezone(WIB)
            if start.date() != now_wib.date():
                continue
            if start <= now_wib < start + timedelta(hours=3):
                return _format_row(location, start, row)
            if now_wib < start <= now_wib + timedelta(hours=3):
                if upcoming is None or start < upcoming[0]:
                    upcoming = (start, row)
    if upcoming is not None:
        return _format_row(location, upcoming[0], upcoming[1])
    raise ValueError("Tidak ada prakiraan pada jam ini")


class WeatherView(APIView):
    permission_classes = [AllowAny]
    authentication_classes = []

    def get(self, request):
        key = f"bmkg-weather:{ADM4}"
        try:
            payload = cache.get(key)
            if payload is None:
                response = requests.get(
                    "https://api.bmkg.go.id/publik/prakiraan-cuaca",
                    params={"adm4": ADM4},
                    timeout=5,
                )
                response.raise_for_status()
                payload = response.json()
                forecast = current_forecast(payload, timezone.now())
                cache.set(key, payload, 600)
            else:
                forecast = current_forecast(payload, timezone.now())
            return ok(forecast)
        except (requests.RequestException, ValueError, KeyError, IndexError, TypeError):
            return Response({"message": "Prakiraan belum tersedia."}, status=503)
