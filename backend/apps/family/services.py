"""Aturan bisnis grup keluarga."""

from django.db.models import OuterRef, Subquery
from django.utils import timezone
from rest_framework.exceptions import PermissionDenied

from apps.family.models import (
    FamilyGroup,
    FamilyInvitation,
    FamilyMembership,
    SafetyStatus,
)


def expire_stale_invitations(invited_user=None, family_group=None, group_ids=None):
    """Tandai undangan pending yang lewat waktu sebagai ``expired``.

    Dipanggil di luar blok transaksi yang melempar exception, sehingga
    perubahan status tidak ikut ter-rollback bersama penolakan/validasi.
    """
    queryset = FamilyInvitation.objects.filter(
        status=FamilyInvitation.Status.PENDING,
        expires_at__lte=timezone.now(),
    )
    if invited_user is not None:
        queryset = queryset.filter(invited_user=invited_user)
    if family_group is not None:
        queryset = queryset.filter(family_group=family_group)
    if group_ids is not None:
        queryset = queryset.filter(family_group_id__in=group_ids)
    return queryset.update(status=FamilyInvitation.Status.EXPIRED, updated_at=timezone.now())


def active_membership(group, user):
    return FamilyMembership.objects.filter(
        family_group=group, user=user, status=FamilyMembership.Status.ACTIVE
    ).first()


def require_member(group, user):
    membership = active_membership(group, user)
    if membership is None:
        raise PermissionDenied("Anda bukan anggota aktif grup ini.")
    return membership


def require_admin(group, user):
    membership = require_member(group, user)
    if not membership.is_group_admin:
        raise PermissionDenied("Hanya admin grup yang dapat melakukan aksi ini.")
    return membership


def active_admin_count(group):
    return FamilyMembership.objects.filter(
        family_group=group,
        status=FamilyMembership.Status.ACTIVE,
        is_group_admin=True,
    ).count()


def members_with_latest_status(group):
    latest = SafetyStatus.objects.filter(family_group=group, user=OuterRef("user")).order_by(
        "-created_at"
    )

    return (
        FamilyMembership.objects.filter(family_group=group, status=FamilyMembership.Status.ACTIVE)
        .select_related("user")
        .annotate(
            latest_status=Subquery(latest.values("status")[:1]),
            latest_message=Subquery(latest.values("message")[:1]),
            latest_note=Subquery(latest.values("location_note")[:1]),
            latest_battery=Subquery(latest.values("battery_level")[:1]),
            latest_at=Subquery(latest.values("created_at")[:1]),
        )
        .order_by("joined_at")
    )


def need_help_count(group):
    """Anggota aktif yang **laporan terakhirnya** berstatus ``need_help``.

    Menghitung laporan terakhir tiap anggota, bukan semua laporan historis:
    anggota yang pernah minta bantuan lalu melapor aman tidak lagi dihitung.
    """
    latest = SafetyStatus.objects.filter(family_group=group, user=OuterRef("user")).order_by(
        "-created_at"
    )
    return (
        FamilyMembership.objects.filter(family_group=group, status=FamilyMembership.Status.ACTIVE)
        .annotate(latest_status=Subquery(latest.values("status")[:1]))
        .filter(latest_status=SafetyStatus.Value.NEED_HELP)
        .count()
    )


def group_by_invite_code(code):
    return FamilyGroup.objects.filter(invite_code=code.strip().upper()).first()
