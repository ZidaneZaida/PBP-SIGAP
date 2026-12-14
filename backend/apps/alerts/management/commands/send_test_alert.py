"""Kirim peringatan gempa LATIHAN lewat jalur push yang sama dengan gempa asli.

Dipakai saat pameran agar alur notifikasi nyata (server -> FCM -> HP) bisa
didemonstrasikan tanpa menunggu gempa sungguhan. Peringatan SELALU berlabel
"LATIHAN" supaya tidak disalahartikan sebagai peringatan BMKG.
"""

from datetime import timedelta

from django.conf import settings
from django.core.management.base import BaseCommand
from django.utils import timezone

from apps.alerts.models import Alert
from apps.alerts.services import bmkg_source
from apps.alerts.views import _push_alert


class Command(BaseCommand):
    help = "Buat peringatan gempa LATIHAN (alami kedaluwarsa) dan kirim push."

    def add_arguments(self, parser):
        """Opsi magnitudo & durasi dibuat eksplisit agar demo bisa diulang."""
        parser.add_argument(
            "--magnitude",
            type=float,
            default=6.0,
            help="Magnitudo peringatan latihan (default 6.0).",
        )
        parser.add_argument(
            "--minutes",
            type=int,
            default=10,
            help="Umur peringatan latihan dalam menit (default 10).",
        )

    def handle(self, *args, **options):
        magnitude = options["magnitude"]
        minutes = options["minutes"]
        now = timezone.now()

        # Data BMKG fiktif sengaja tidak diberi sumber BMKG agar audit trail
        # tidak mencampur latihan dengan peristiwa nyata.
        alert = Alert.objects.create(
            source=bmkg_source(),
            disaster_type=Alert.DisasterType.EARTHQUAKE,
            title=f"[LATIHAN] Gempa M{magnitude} — Kota Padang",
            description=(
                "Latihan alur peringatan SIGAP. Ini BUKAN peringatan BMKG "
                "asli. Tidak ada gempa yang terjadi."
            ),
            severity=Alert.Severity.AWAS,
            status=Alert.Status.ACTIVE,
            affected_area="Kota Padang (LATIHAN)",
            latitude=settings.PADANG_LAT,
            longitude=settings.PADANG_LON,
            magnitude=magnitude,
            depth_km=10,
            felt_description="Latihan pameran",
            published_at=now,
            expires_at=now + timedelta(minutes=minutes),
            is_from_bmkg=False,
        )

        sent = _push_alert(alert)
        self.stdout.write(
            self.style.SUCCESS(
                f"Peringatan LATIHAN dibuat ({alert.id}); FCM menerima {sent} pesan "
                f"dan aktif hingga {alert.expires_at:%Y-%m-%d %H:%M}."
            )
        )
