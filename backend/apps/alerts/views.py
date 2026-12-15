"""Endpoint peringatan bencana."""

import hmac
import logging
from datetime import timedelta

from django.conf import settings
from django.http import Http404
from django.utils import timezone
from django.utils.dateparse import parse_date
from rest_framework.exceptions import PermissionDenied
from rest_framework.generics import ListAPIView
from rest_framework.permissions import AllowAny, IsAuthenticated
from rest_framework.views import APIView

from apps.alerts.models import Alert
from apps.alerts.serializers import (
    AlertDetailSerializer,
    AlertListSerializer,
    AlertWriteSerializer,
)
from apps.alerts.services import (
    active_alerts_queryset,
    is_emergency_alert,
    latest_active_alert,
    sync_bmkg_alerts,
)
from apps.common.audit import log_action
from apps.common.permissions import IsOfficer
from apps.common.responses import ok
from apps.notifications import fcm

logger = logging.getLogger(__name__)


class AlertListView(ListAPIView):
    permission_classes = [AllowAny]
    serializer_class = AlertListSerializer

    # Batas jendela riwayat: cukup untuk 30 hari, mencegah query tanpa batas.
    MAX_HISTORY_DAYS = 90

    def get_queryset(self):
        qs = Alert.objects.select_related("source")
        params = self.request.query_params

        status = params.get("status", "active")
        if status == "active":
            qs = active_alerts_queryset()
        elif status != "all":
            qs = qs.filter(status=status)
        if dtype := params.get("disaster_type"):
            qs = qs.filter(disaster_type=dtype)
        if raw := params.get("date_from"):
            if date := parse_date(raw):
                qs = qs.filter(published_at__date__gte=date)
        if raw := params.get("date_to"):
            if date := parse_date(raw):
                qs = qs.filter(published_at__date__lte=date)
        if raw := params.get("days"):
            days = self._parse_days(raw)
            if days:
                qs = qs.filter(published_at__gte=timezone.now() - timedelta(days=days))
        return qs.order_by("-published_at")

    def _parse_days(self, raw):
        """`days` divalidasi ke rentang 1..MAX_HISTORY_DAYS; 0 berarti "abaikan"."""
        try:
            days = int(raw)
        except (TypeError, ValueError):
            return 0
        return days if 1 <= days <= self.MAX_HISTORY_DAYS else 0



class AlertLatestView(APIView):
    permission_classes = [AllowAny]

    def get(self, request):
        """Kembalikan peringatan aktif terbaru + penanda mode darurat.

        Aplikasi memakai ``is_emergency`` untuk memutuskan transisi ke mode
        darurat; ``source_updated_at`` memberi tahu kapan data BMKG terakhir
        tersinkron agar UI tidak menampilkan data lama tanpa keterangan.
        """
        try:
            sync_bmkg_alerts()
        except Exception:
            logger.exception("Sinkronisasi BMKG gagal")

        alert = latest_active_alert()
        data = AlertDetailSerializer(alert).data if alert else None
        return ok(
            {
                "alert": data,
                "is_emergency": is_emergency_alert(alert),
                "source_updated_at": getattr(alert, "published_at", None),
            },
            "Data dapat tertunda hingga 60 detik dari sumber.",
        )


class AlertDetailView(APIView):
    permission_classes = [AllowAny]

    def get(self, request, pk):
        alert = Alert.objects.select_related("source").filter(pk=pk).first()
        if not alert:
            from rest_framework.exceptions import NotFound

            raise NotFound("Peringatan tidak ditemukan.")
        return ok(AlertDetailSerializer(alert).data)


class InternalSyncBmkgView(APIView):
    """Trigger sinkronisasi BMKG dari cron eksternal (cron-job.org, dst.).

    Vercel serverless tidak punya scheduler berjalan terus, sehingga pengecekan
    gempa bergantung pada panggilan berkala dari luar. Endpoint mengembalikan
    404 (bukan 403) saat token tidak dikonfigurasi agar keberadaannya tidak
    bisa dienumerasi pada instance yang tidak memakainya.
    """

    authentication_classes = []
    permission_classes = [AllowAny]
    throttle_classes = []

    def post(self, request):
        expected = settings.INTERNAL_SYNC_TOKEN
        if not expected:
            raise Http404()

        provided = request.headers.get("X-Internal-Token", "")
        if not hmac.compare_digest(provided, expected):
            raise PermissionDenied("Token sinkronisasi tidak valid.")

        try:
            created, skipped = sync_bmkg_alerts()
        except Exception:
            logger.exception("Sinkronisasi BMKG via cron gagal")
            return ok({"created": 0, "skipped": 0}, "Sinkronisasi gagal.", 502)

        notified = 0
        emergensi = 0
        if created:
            latest = latest_active_alert()
            if is_emergency_alert(latest):
                emergensi = 1
                notified = _push_alert(latest)
        return ok(
            {
                "created": created,
                "skipped": skipped,
                "emergency_alerts": emergensi,
                "notified_devices": notified,
            },
            "Sinkronisasi selesai. Angka FCM adalah pesan yang diterima, "
            "bukan jumlah perangkat yang menampilkan.",
        )


def _push_alert(alert):
    """Kirim push untuk peringatan darurat; 0 bila FCM tidak aktif/gagal.

    Kegagalan FCM tidak boleh menggagalkan sinkronisasi: data gempa tetap
    tersimpan agar aplikasi tetap menampilkannya saat dibuka.
    """
    try:
        from apps.accounts.models import DeviceToken

        tokens = list(
            DeviceToken.objects.filter(
                user__profile__alert_enabled=True, user__is_active=True
            ).values_list("fcm_token", flat=True)
        )
        return fcm.send_to_tokens(
            tokens,
            title=alert.title,
            body=alert.affected_area,
            data={
                "type": "alert",
                "alert_id": str(alert.id),
                **({"expires_at": alert.expires_at.isoformat()} if alert.expires_at else {}),
            },
            expires_at=alert.expires_at,
        )
    except Exception:
        logger.exception("Gagal mengirim FCM pasca-sinkronisasi BMKG")
        return 0


class OfficerAlertListCreateView(APIView):
    permission_classes = [IsAuthenticated, IsOfficer]

    def get(self, request):
        qs = Alert.objects.select_related("source").order_by("-published_at")[:50]
        return ok(AlertListSerializer(qs, many=True).data)

    def post(self, request):
        serializer = AlertWriteSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        alert = serializer.save(
            created_by=request.user,
            status=Alert.Status.ACTIVE,
            published_at=timezone.now(),
        )

        sent = 0
        fcm_error = None
        try:
            from apps.accounts.models import DeviceToken

            tokens = list(
                DeviceToken.objects.filter(
                    user__profile__alert_enabled=True, user__is_active=True
                ).values_list("fcm_token", flat=True)
            )
            # Tanpa batas waktu, simpan peringatan tetapi jangan antrekan push.
            if alert.expires_at and alert.expires_at > timezone.now():
                sent = fcm.send_to_tokens(
                    tokens, title=alert.title, body=alert.affected_area,
                    data={"type": "alert", "alert_id": str(alert.id),
                          "expires_at": alert.expires_at.isoformat()},
                    expires_at=alert.expires_at,
                )
        except Exception as exc:
            logger.exception("Gagal mengirim FCM")
            fcm_error = str(exc)

        log_action(request, "create_alert", alert)

        payload = AlertDetailSerializer(alert).data
        payload["notified_devices"] = sent
        if fcm_error:
            payload["fcm_error"] = fcm_error
        return ok(payload, f"Peringatan aktif. FCM menerima {sent} pesan; penayangan tidak terkonfirmasi.", 201)


class OfficerAlertDetailView(APIView):
    permission_classes = [IsAuthenticated, IsOfficer]

    def patch(self, request, pk):
        alert = Alert.objects.filter(pk=pk).first()
        if not alert:
            from rest_framework.exceptions import NotFound

            raise NotFound("Peringatan tidak ditemukan.")

        status = request.data.get("status")
        if status not in Alert.Status.values:
            from rest_framework.exceptions import ValidationError

            raise ValidationError({"status": "Nilai status tidak valid."})

        old = alert.status
        alert.status = status
        alert.save(update_fields=["status", "updated_at"])
        log_action(
            request,
            "update_alert_status",
            alert,
            details={"old": old, "new": status},
        )
        return ok(AlertDetailSerializer(alert).data, "Status peringatan diperbarui")
