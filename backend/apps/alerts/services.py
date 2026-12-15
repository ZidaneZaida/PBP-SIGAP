"""Lazy-fetch data gempa BMKG + simpan alert relevan Padang."""

import logging
from datetime import datetime, timedelta

import requests
from django.conf import settings
from django.core.cache import cache
from django.db.models import Q
from django.utils import timezone

from apps.alerts.models import Alert, Source
from apps.common.geo import haversine_m

logger = logging.getLogger(__name__)

CACHE_KEY = "bmkg:gempadirasakan"
BMKG_SOURCE_NAME = "BMKG"
EARTHQUAKE_EMERGENCY_HOURS = 2
DEFAULT_MANUAL_ALERT_HOURS = 6


def bmkg_source():
    source, _ = Source.objects.get_or_create(
        name=BMKG_SOURCE_NAME,
        defaults={
            "source_url": "https://data.bmkg.go.id",
            "source_type": Source.SourceType.GOVERNMENT_API,
            "description": "Badan Meteorologi, Klimatologi, dan Geofisika",
        },
    )
    return source


def _parse_dt(raw):
    if not raw:
        return None
    try:
        return datetime.fromisoformat(str(raw).replace("Z", "+00:00"))
    except ValueError:
        return None


def _parse_float(raw):
    try:
        return float(str(raw).replace(" km", "").strip())
    except (TypeError, ValueError):
        return None


def _to_meter_coords(raw):
    try:
        lat_s, lon_s = str(raw).split(",")
        return float(lat_s), float(lon_s)
    except (ValueError, AttributeError):
        return None, None


def parse_gempa(item):
    lat, lon = _to_meter_coords(item.get("Coordinates"))
    if lat is None:
        return None

    distance_km = haversine_m(settings.PADANG_LAT, settings.PADANG_LON, lat, lon) / 1000
    if distance_km > settings.PADANG_RADIUS_KM:
        return None

    return {
        "latitude": lat,
        "longitude": lon,
        "magnitude": _parse_float(item.get("Magnitude")),
        "depth_km": _parse_float(item.get("Kedalaman")),
        "felt_description": (item.get("Dirasakan") or "")[:300],
        "wilayah": (item.get("Wilayah") or "")[:300],
        "bmkg_datetime": _parse_dt(item.get("DateTime")),
        "distance_km": round(distance_km, 1),
    }


def fetch_bmkg_earthquakes(force=False):
    """Ambil gempa relevan dari BMKG (cache 60 detik)."""
    if not force:
        cached = cache.get(CACHE_KEY)
        if cached is not None:
            return cached

    try:
        response = requests.get(settings.BMKG_GEMPA_URL, timeout=6)
        response.raise_for_status()
        items = response.json()["Infogempa"]["gempa"]
    except (requests.RequestException, KeyError, ValueError) as exc:
        logger.warning("Gagal mengambil data BMKG: %s", exc)
        cache.set(CACHE_KEY, [], 30)
        return []

    parsed = [row for row in (parse_gempa(item) for item in items) if row]
    cache.set(CACHE_KEY, parsed, settings.BMKG_CACHE_TTL)
    return parsed


def sync_bmkg_alerts(
    alert_magnitude=5.0,
    expire_hours=EARTHQUAKE_EMERGENCY_HOURS,
):
    """Simpan gempa BMKG yang belum ada. Mengembalikan (created, skipped).

    Gempa berkekuatan >= ``alert_magnitude`` diberi ``expires_at`` berjangkar ke
    ``bmkg_datetime`` (bukan waktu sinkronisasi) sehingga gempa lama tidak
    pernah memicu mode darurat; gempa di bawah ambang atau sudah lewat jendela
    langsung disimpan sebagai ``EXPIRED`` untuk riwayat.
    """
    source = bmkg_source()
    now = timezone.now()
    created = skipped = 0

    for row in fetch_bmkg_earthquakes():
        if not row["bmkg_datetime"]:
            skipped += 1
            continue
        magnitude = row["magnitude"]
        is_major = magnitude is not None and magnitude >= alert_magnitude
        expires_at = (
            row["bmkg_datetime"] + timedelta(hours=expire_hours) if is_major else None
        )
        is_still_active = bool(is_major and expires_at is not None and expires_at > now)
        _, was_created = Alert.objects.get_or_create(
            source=source,
            bmkg_datetime=row["bmkg_datetime"],
            defaults={
                "disaster_type": Alert.DisasterType.EARTHQUAKE,
                "title": f"Gempa M{row['magnitude']} — {row['wilayah']}"[:300],
                "description": (
                    f"Gempa magnitudo {row['magnitude']} pada kedalaman "
                    f"{row['depth_km']} km. {row['wilayah']}."
                ),
                "affected_area": row["wilayah"] or "Kota Padang",
                "latitude": row["latitude"],
                "longitude": row["longitude"],
                "magnitude": row["magnitude"],
                "depth_km": int(row["depth_km"]) if row["depth_km"] else None,
                "felt_description": row["felt_description"],
                "status": (
                    Alert.Status.ACTIVE if is_still_active else Alert.Status.EXPIRED
                ),
                "published_at": row["bmkg_datetime"],
                "expires_at": expires_at,
                "is_from_bmkg": True,
                "source_reference_url": "https://data.bmkg.go.id/gempabumi/",
            },
        )
        if was_created:
            created += 1
        else:
            skipped += 1

    return created, skipped


def active_alerts_queryset(
    now=None,
    max_earthquake_hours=EARTHQUAKE_EMERGENCY_HOURS,
):
    """Query peringatan yang benar-benar masih aktif dan belum melewati jendela darurat."""
    now = now or timezone.now()
    eq_cutoff = now - timedelta(hours=max_earthquake_hours)
    manual_cutoff = now - timedelta(hours=DEFAULT_MANUAL_ALERT_HOURS)
    return (
        Alert.objects.filter(status=Alert.Status.ACTIVE)
        .select_related("source")
        .exclude(expires_at__lte=now)
        .exclude(
            Q(
                disaster_type=Alert.DisasterType.EARTHQUAKE,
                published_at__lt=eq_cutoff,
            )
        )
        .exclude(Q(expires_at__isnull=True, published_at__lt=manual_cutoff))
    )


def latest_active_alert():
    """Peringatan aktif yang paling baru dan masih dalam jendela berlaku."""
    return active_alerts_queryset().order_by("-published_at").first()


def is_emergency_alert(
    alert,
    alert_magnitude=5.0,
    max_earthquake_hours=EARTHQUAKE_EMERGENCY_HOURS,
):
    """True bila peringatan layak memicu mode darurat di aplikasi.

    Gempa hanya memicu mode darurat selama ``max_earthquake_hours`` jam sejak
    kejadian; gempa BMKG juga wajib >= ``alert_magnitude``.
    """
    if alert is None or alert.status != Alert.Status.ACTIVE:
        return False
    now = timezone.now()
    if alert.expires_at is not None and alert.expires_at <= now:
        return False
    if alert.disaster_type == Alert.DisasterType.EARTHQUAKE:
        if alert.published_at < now - timedelta(hours=max_earthquake_hours):
            return False
        if alert.is_from_bmkg:
            return alert.magnitude is not None and alert.magnitude >= alert_magnitude
        return True
    if alert.expires_at is None and alert.published_at < now - timedelta(
        hours=DEFAULT_MANUAL_ALERT_HOURS
    ):
        return False
    return True


def expire_stale_alerts():
    now = timezone.now()
    return Alert.objects.filter(
        status=Alert.Status.ACTIVE, expires_at__lt=now
    ).update(status=Alert.Status.EXPIRED)
