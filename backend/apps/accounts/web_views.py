"""Tampilan web mandiri untuk mengatur ulang kata sandi melalui tautan email."""

from django.conf import settings
from django.contrib.auth.tokens import default_token_generator
from django.core.cache import cache
from django.shortcuts import render
from django.utils.encoding import force_str
from django.utils.http import urlsafe_base64_decode
from django.views import View
from rest_framework.exceptions import ValidationError

from apps.accounts.models import User
from apps.accounts.serializers import PasswordResetConfirmSerializer
from apps.accounts.sessions import revoke_all_refresh_tokens
from apps.common.audit import client_ip
from apps.common.throttling import parse_window


def _apply_security_headers(response):
    """Menambahkan header keamanan agar token di URL tidak tersimpan atau bocor."""
    response["Cache-Control"] = "no-store"
    response["Referrer-Policy"] = "no-referrer"
    return response


def _validate_uid_token(uid, token):
    """Memeriksa apakah pasangan uid dan token valid untuk pengguna aktif."""
    if not uid or not token:
        return None
    try:
        user_id = force_str(urlsafe_base64_decode(uid))
        user = User.objects.get(pk=user_id, is_active=True)
    except (ValueError, TypeError, User.DoesNotExist):
        return None
    if not default_token_generator.check_token(user, token):
        return None
    return user


def _flatten_errors(detail):
    """Mengubah struktur error DRF menjadi daftar pesan teks yang ramah dibaca."""
    messages = []
    if isinstance(detail, dict):
        for val in detail.values():
            messages.extend(_flatten_errors(val))
    elif isinstance(detail, list):
        for item in detail:
            messages.extend(_flatten_errors(item))
    else:
        messages.append(str(detail))
    return messages


def _is_rate_limited(request):
    """Membatasi percobaan POST reset kata sandi per IP lewat cache Django."""
    rates = settings.REST_FRAMEWORK.get("DEFAULT_THROTTLE_RATES", {})
    limit, window = parse_window(rates.get("password_reset_confirm", "10/hour"))
    if not limit or not window:
        return False
    ip = client_ip(request) or "unknown"
    key = f"web_pwd_reset:{ip}"
    count = cache.get(key, 0)
    if count >= limit:
        return True
    if count == 0:
        cache.set(key, 1, timeout=window)
    else:
        cache.incr(key)
    return False


class PasswordResetPageView(View):
    """Halaman web Django untuk menetapkan kata sandi baru dari tautan email."""

    template_name = "accounts/password_reset.html"

    def _render_state(self, request, state, *, status=200, uid="", token="", errors=None):
        """Merender template reset kata sandi lengkap dengan header keamanan."""
        response = render(
            request,
            self.template_name,
            {
                "state": state,
                "uid": uid,
                "token": token,
                "errors": errors or [],
            },
            status=status,
        )
        return _apply_security_headers(response)

    def get(self, request):
        """Menampilkan form kata sandi baru bila uid dan token di query valid."""
        uid = request.GET.get("uid", "").strip()
        token = request.GET.get("token", "").strip()
        if _validate_uid_token(uid, token) is None:
            return self._render_state(request, "invalid", status=400)
        return self._render_state(request, "form", status=200, uid=uid, token=token)

    def post(self, request):
        """Memvalidasi sandi baru, menyimpannya, dan mencabut seluruh sesi lama."""
        if _is_rate_limited(request):
            return self._render_state(
                request,
                "invalid",
                status=429,
                errors=["Terlalu banyak percobaan. Silakan coba lagi nanti."],
            )

        uid = request.POST.get("uid", "").strip()
        token = request.POST.get("token", "").strip()
        serializer = PasswordResetConfirmSerializer(
            data={
                "uid": uid,
                "token": token,
                "new_password": request.POST.get("new_password", ""),
                "new_password_confirm": request.POST.get("new_password_confirm", ""),
            }
        )
        try:
            serializer.is_valid(raise_exception=True)
        except ValidationError as exc:
            detail = exc.detail if isinstance(exc.detail, dict) else {}
            if "token" in detail or "uid" in detail:
                return self._render_state(
                    request,
                    "invalid",
                    status=400,
                    errors=_flatten_errors(detail),
                )
            return self._render_state(
                request,
                "form",
                status=400,
                uid=uid,
                token=token,
                errors=_flatten_errors(detail),
            )

        user = serializer.save()
        revoke_all_refresh_tokens(user)
        return self._render_state(request, "success", status=200)

