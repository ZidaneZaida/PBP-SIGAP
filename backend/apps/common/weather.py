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


def current_forecast(payload, now):
    location = payload["lokasi"]
    if location["adm4"] != ADM4:
        raise ValueError("Wilayah tidak cocok")
    for day in payload["data"][0]["cuaca"]:
        for row in day:
            start = datetime.fromisoformat(row["datetime"]).astimezone(WIB)
            if start.date() == now.astimezone(WIB).date() and start <= now < start + timedelta(
                hours=3
            ):
                return {
                    "area": location["desa"],
                    "time": start.isoformat(),
                    "temperature": row["t"],
                    "description": row["weather_desc"],
                    "humidity": row["hu"],
                    "wind": row["ws"],
                }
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
