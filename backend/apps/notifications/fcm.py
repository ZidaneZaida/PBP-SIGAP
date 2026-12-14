"""Pengiriman push notification via FCM. Gagal kirim tidak boleh menggagalkan request."""

import json
import logging
from datetime import timedelta

from django.conf import settings
from django.utils import timezone

from apps.accounts.models import DeviceToken

logger = logging.getLogger(__name__)

_app = None
_initialized = False


def _firebase_app():
    global _app, _initialized
    if _initialized:
        return _app
    _initialized = True

    raw = settings.FIREBASE_CREDENTIALS_JSON
    if not raw:
        logger.info("FCM dilewati: FIREBASE_CREDENTIALS_JSON kosong")
        return None

    try:
        import firebase_admin
        from firebase_admin import credentials

        if not firebase_admin._apps:
            firebase_admin.initialize_app(credentials.Certificate(json.loads(raw)))
        _app = firebase_admin.get_app()
    except Exception:
        logger.exception("Inisialisasi Firebase gagal")
        _app = None
    return _app


def send_to_tokens(tokens, title, body, data=None, *, expires_at=None):
    """Jumlah diterima FCM, bukan jumlah perangkat yang menampilkan pesan."""
    tokens = list(dict.fromkeys(t for t in tokens if t))
    if not tokens or _firebase_app() is None:
        return 0
    from firebase_admin import messaging

    accepted = 0
    for i in range(0, len(tokens), 500):
        batch = tokens[i : i + 500]
        android = messaging.AndroidConfig(
            priority="high",
            notification=messaging.AndroidNotification(
                channel_id="sigap_alert", default_sound=True, default_vibrate_timings=True
            ),
        )
        options = {"android": android}
        if expires_at is not None:
            seconds = min(2419200, int((expires_at - timezone.now()).total_seconds()))
            if seconds <= 0:
                break
            android.ttl = timedelta(seconds=seconds)
            options["webpush"] = messaging.WebpushConfig(headers={"TTL": str(seconds)})
        try:
            message = messaging.MulticastMessage(
                notification=messaging.Notification(title=title, body=body),
                data={k: str(v) for k, v in (data or {}).items()},
                tokens=batch,
                **options,
            )
            response = messaging.send_each_for_multicast(message)
            accepted += response.success_count
            _cleanup(batch, response)
        except Exception:
            logger.exception("Pengiriman batch FCM gagal")
    return accepted


def _cleanup(tokens, response):
    dead = []
    for token, result in zip(tokens, response.responses, strict=False):
        if result.exception and "registration-token-not-registered" in str(result.exception):
            dead.append(token)
    if dead:
        DeviceToken.objects.filter(fcm_token__in=dead).delete()


def send_to_users(users, title, body, data=None, preference="alert_enabled"):
    tokens = list(
        DeviceToken.objects.filter(
            user__in=users, user__is_active=True, **{f"user__profile__{preference}": True}
        ).values_list("fcm_token", flat=True)
    )
    return send_to_tokens(tokens, title, body, data)


def send_to_group(group, title, body, data=None, exclude_user=None):
    from apps.family.models import FamilyMembership

    members = FamilyMembership.objects.filter(
        family_group=group, status=FamilyMembership.Status.ACTIVE
    ).select_related("user")
    if exclude_user is not None:
        members = members.exclude(user=exclude_user)

    return send_to_users(members.values("user_id"), title, body, data, preference="family_enabled")
