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

# Peta wilayah 11 kecamatan Kota Padang ke kode adm4 BMKG (terverifikasi HTTP 200).
PADANG_AREAS: dict[str, tuple[str, float, float]] = {
    "13.71.01.1001": ("Padang Selatan", -0.95565, 100.36246),
    "13.71.02.1001": ("Padang Timur", -0.94717, 100.36615),
    "13.71.03.1001": ("Padang Barat", -0.92506, 100.35520),
    "13.71.04.1001": ("Padang Utara", -0.89633, 100.35429),
    "13.71.05.1001": ("Bungus Teluk Kabung", -1.00775, 100.44428),
    "13.71.06.1001": ("Lubuk Begalung", -0.95180, 100.41689),
    "13.71.07.1001": ("Lubuk Kilangan", -0.93500, 100.52198),
    "13.71.08.1001": ("Pauh", -0.88593, 100.50522),
    "13.71.09.1001": ("Kuranji", -0.93107, 100.40230),
    "13.71.10.1001": ("Nanggalo", -0.89697, 100.37059),
    "13.71.11.1001": ("Koto Tangah", -0.78960, 100.39859),
}


def resolve_adm4(
    adm4: str | None = None,
    lat: float | None = None,
    lon: float | None = None,
) -> str:
    """Tentukan kode adm4 BMKG Kota Padang dari whitelist adm4 atau koordinat terdekat."""
    if adm4 is not None and adm4.strip():
        code = adm4.strip()
        if code not in PADANG_AREAS:
            raise ValueError("Kode wilayah tidak dikenal")
        return code

    if lat is not None and lon is not None:
        if not (-90.0 <= lat <= 90.0 and -180.0 <= lon <= 180.0):
            raise ValueError("Koordinat di luar jangkauan")
        return min(
            PADANG_AREAS,
            key=lambda code: (lat - PADANG_AREAS[code][1]) ** 2
            + (lon - PADANG_AREAS[code][2]) ** 2,
        )

    if lat is not None or lon is not None:
        raise ValueError("Koordinat lat dan lon harus berpasangan")

    return ADM4


def _format_row(location, start, row):
    """Susun ringkasan prakiraan cuaca 3-jaman untuk respons Beranda."""
    return {
        "area": location["desa"],
        "kecamatan": location.get("kecamatan", ""),
        "adm4": location.get("adm4", ADM4),
        "time": start.isoformat(),
        "temperature": row["t"],
        "description": row["weather_desc"],
        "humidity": row["hu"],
        "wind": row["ws"],
    }


def current_forecast(payload, now, expected_adm4: str = ADM4):
    """Ambil slot prakiraan aktif, atau slot terdekat hari ini (mis. 00:00-00:59 WIB)."""
    location = payload["lokasi"]
    if location["adm4"] != expected_adm4:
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
        adm4_param = request.query_params.get("adm4")
        lat_raw = request.query_params.get("lat")
        lon_raw = request.query_params.get("lon")
        try:
            if (lat_raw is None) != (lon_raw is None):
                raise ValueError("Koordinat tidak lengkap")
            lat = float(lat_raw) if lat_raw is not None else None
            lon = float(lon_raw) if lon_raw is not None else None
            target_adm4 = resolve_adm4(adm4=adm4_param, lat=lat, lon=lon)
        except ValueError:
            return Response({"message": "Parameter wilayah tidak valid."}, status=400)

        key = f"bmkg-weather:{target_adm4}"
        try:
            payload = cache.get(key)
            if payload is None:
                response = requests.get(
                    "https://api.bmkg.go.id/publik/prakiraan-cuaca",
                    params={"adm4": target_adm4},
                    timeout=5,
                )
                response.raise_for_status()
                payload = response.json()
                forecast = current_forecast(
                    payload, timezone.now(), expected_adm4=target_adm4
                )
                cache.set(key, payload, 600)
            else:
                forecast = current_forecast(
                    payload, timezone.now(), expected_adm4=target_adm4
                )
            return ok(forecast)
        except (requests.RequestException, ValueError, KeyError, IndexError, TypeError):
            return Response({"message": "Prakiraan belum tersedia."}, status=503)
