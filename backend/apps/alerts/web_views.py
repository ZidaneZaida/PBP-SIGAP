"""Panel web petugas SIGAP untuk mengirim latihan & push notifikasi FCM."""

from datetime import timedelta

from django.conf import settings
from django.contrib import messages
from django.contrib.auth import authenticate, login, logout
from django.shortcuts import redirect, render
from django.utils import timezone
from django.views import View

from apps.accounts.models import DeviceToken
from apps.alerts.models import Alert
from apps.alerts.views import _push_alert
from apps.common.audit import log_action


def _is_authorized_officer(user) -> bool:
    """Pastikan pengguna terautentikasi, aktif, dan berhak mengakses panel petugas."""
    return bool(
        user
        and user.is_authenticated
        and user.is_active
        and (getattr(user, "is_officer", False) or user.is_superuser)
    )


def _no_store(response):
    """Tambahkan header anti-cache agar halaman panel tidak tersimpan di browser."""
    response["Cache-Control"] = "no-store"
    return response


class OfficerPanelView(View):
    """Antarmuka web mandiri bertema SIGAP untuk demo & kontrol push alert."""

    template_name = "alerts/officer_panel.html"

    def _panel_context(self, request, *, error=None):
        """Susun konteks panel sesuai status otorisasi pengguna."""
        authorized = _is_authorized_officer(request.user)
        context = {
            "authorized": authorized,
            "error": error,
            "user": request.user,
            "disaster_choices": Alert.DisasterType.choices,
            "severity_choices": Alert.Severity.choices,
        }
        if authorized:
            context.update(
                {
                    "device_count": DeviceToken.objects.filter(
                        user__is_active=True, user__profile__alert_enabled=True
                    ).count(),
                    "active_count": Alert.objects.filter(
                        status=Alert.Status.ACTIVE
                    ).count(),
                    "alerts": Alert.objects.order_by("-published_at")[:10],
                }
            )
        return context

    def _render(self, request, *, status=200, error=None):
        """Render halaman panel petugas dengan header no-store."""
        return _no_store(
            render(
                request,
                self.template_name,
                self._panel_context(request, error=error),
                status=status,
            )
        )

    def get(self, request):
        """Tampilkan halaman login atau dasbor panel petugas SIGAP."""
        return self._render(request)

    def post(self, request):
        """Proses login, logout, kirim latihan, buat peringatan, kirim ulang, atau akhiri."""
        action = request.POST.get("action", "").strip()

        if action == "login":
            email = request.POST.get("email", "").strip().lower()
            password = request.POST.get("password", "")
            user = authenticate(request, username=email, password=password)
            if not _is_authorized_officer(user):
                return self._render(
                    request,
                    status=403,
                    error="Email atau kata sandi salah, atau akun bukan petugas/admin.",
                )
            login(request, user)
            return redirect("officer-panel")

        if action == "logout":
            logout(request)
            return redirect("officer-panel")

        if not _is_authorized_officer(request.user):
            return self._render(
                request,
                status=403,
                error="Silakan masuk dengan akun petugas atau admin.",
            )

        now = timezone.now()

        if action == "quick_drill":
            alert = Alert.objects.create(
                created_by=request.user,
                disaster_type=Alert.DisasterType.EARTHQUAKE,
                title="[LATIHAN] Gempa M6.0 — Kota Padang",
                description=(
                    "Latihan uji push notification SIGAP. Bukan peringatan resmi BMKG."
                ),
                severity=Alert.Severity.AWAS,
                status=Alert.Status.ACTIVE,
                affected_area="Kota Padang (LATIHAN)",
                latitude=settings.PADANG_LAT,
                longitude=settings.PADANG_LON,
                magnitude=6.0,
                depth_km=10,
                published_at=now,
                expires_at=now + timedelta(minutes=2),
                is_from_bmkg=False,
            )
            sent = _push_alert(alert)
            log_action(request, "create_alert", alert)
            messages.success(
                request,
                f"Latihan dikirim. FCM menerima {sent} pesan (aktif 2 menit).",
            )
            return redirect("officer-panel")

        if action == "create":
            title = request.POST.get("title", "").strip()
            description = request.POST.get("description", "").strip()
            affected_area = (
                request.POST.get("affected_area", "").strip() or "Kota Padang"
            )
            disaster_type = request.POST.get("disaster_type", "").strip()
            severity = request.POST.get("severity", "").strip()
            raw_minutes = request.POST.get("minutes", "5").strip()

            try:
                minutes = int(raw_minutes)
            except ValueError:
                minutes = 0

            if (
                not title
                or len(title) > 300
                or not description
                or disaster_type not in Alert.DisasterType.values
                or severity not in Alert.Severity.values
                or not 1 <= minutes <= 120
            ):
                return self._render(
                    request,
                    status=400,
                    error=(
                        "Data peringatan tidak valid. Judul & deskripsi wajib diisi, "
                        "dan durasi harus antara 1 sampai 120 menit."
                    ),
                )

            alert = Alert.objects.create(
                created_by=request.user,
                disaster_type=disaster_type,
                title=title,
                description=description,
                severity=severity,
                status=Alert.Status.ACTIVE,
                affected_area=affected_area[:300],
                latitude=settings.PADANG_LAT,
                longitude=settings.PADANG_LON,
                published_at=now,
                expires_at=now + timedelta(minutes=minutes),
                is_from_bmkg=False,
            )
            sent = _push_alert(alert)
            log_action(request, "create_alert", alert)
            messages.success(
                request,
                f"Peringatan '{alert.title}' aktif {minutes} menit. FCM menerima {sent} pesan.",
            )
            return redirect("officer-panel")

        if action == "resend":
            alert = Alert.objects.filter(pk=request.POST.get("alert_id")).first()
            if not alert:
                return self._render(
                    request, status=400, error="Peringatan tidak ditemukan."
                )
            sent = _push_alert(alert)
            messages.success(
                request,
                f"Push ulang untuk '{alert.title}' diterima FCM ({sent} pesan).",
            )
            return redirect("officer-panel")

        if action == "expire":
            alert = Alert.objects.filter(pk=request.POST.get("alert_id")).first()
            if not alert:
                return self._render(
                    request, status=400, error="Peringatan tidak ditemukan."
                )
            alert.status = Alert.Status.EXPIRED
            alert.save(update_fields=["status", "updated_at"])
            log_action(request, "expire_alert", alert)
            messages.success(
                request,
                "Peringatan diakhiri. Beranda aplikasi kembali normal.",
            )
            return redirect("officer-panel")

        return self._render(request, status=400, error="Aksi tidak dikenali.")
