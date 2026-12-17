"""Seed demo data kaya untuk akun Budi Santoso (uji.warga@sigap.id).

Dirancang idempotent agar aman dijalankan berulang di database staging/pameran
tanpa mengubah kata sandi akun yang sudah ada maupun menduplikasi baris status.
"""

from datetime import timedelta

from django.core.management.base import BaseCommand, CommandError
from django.db import transaction
from django.utils import timezone

from apps.accounts.models import User, UserProfile
from apps.damage_assessment.models import DamageReport
from apps.family.models import (
    FamilyGroup,
    FamilyInvitation,
    FamilyMembership,
    MemberAlias,
    SafetyStatus,
)

DEMO_FAMILY_MEMBERS = [
    {
        "email": "ibu.santoso@sigap.id",
        "full_name": "Ratna Dewi",
        "phone": "081275100011",
        "primary_area": "Padang Utara",
        "address_note": "Jl. Khatib Sulaiman, Padang Utara",
    },
    {
        "email": "ayah.santoso@sigap.id",
        "full_name": "Hendra Santoso",
        "phone": "081275100012",
        "primary_area": "Padang Utara",
        "address_note": "Jl. Khatib Sulaiman, Padang Utara",
    },
    {
        "email": "nadia.santoso@sigap.id",
        "full_name": "Nadia Putri",
        "phone": "081275100013",
        "primary_area": "Padang Timur",
        "address_note": "Jl. Andalas, Padang Timur",
    },
    {
        "email": "raka.santoso@sigap.id",
        "full_name": "Raka Pratama",
        "phone": "081275100014",
        "primary_area": "Kuranji",
        "address_note": "Bypass Kuranji, Kota Padang",
    },
]


class Command(BaseCommand):
    """Lengkapi data keluarga & laporan kerusakan demo untuk Budi Santoso."""

    help = "Lengkapi data keluarga, undangan, alias, status keselamatan, dan laporan Budi Santoso."

    def _get_required_user(self, email: str) -> User:
        user = User.objects.filter(email=email).first()
        if user is None:
            raise CommandError(f"Akun wajib tidak ditemukan di database: {email}")
        return user

    def _ensure_citizen(self, spec: dict) -> tuple[User, bool]:
        user = User.objects.filter(email=spec["email"]).first()
        created = False
        if user is None:
            user = User(
                email=spec["email"],
                full_name=spec["full_name"],
                role=User.Role.CITIZEN,
                is_active=True,
                is_staff=False,
            )
            user.set_unusable_password()
            user.save()
            created = True

        profile, _ = UserProfile.objects.get_or_create(user=user)
        updated_fields = []
        for field in ("phone", "primary_area", "address_note"):
            if not getattr(profile, field) and spec[field]:
                setattr(profile, field, spec[field])
                updated_fields.append(field)
        if updated_fields:
            profile.save(update_fields=[*updated_fields, "updated_at"])
        return user, created

    def _ensure_group(self, name: str, created_by: User) -> tuple[FamilyGroup, bool]:
        group = FamilyGroup.objects.filter(name=name, created_by=created_by).first()
        created = False
        now = timezone.now()
        if group is None:
            group = FamilyGroup.objects.create(
                name=name,
                created_by=created_by,
                invite_code_expires_at=now + timedelta(days=30),
            )
            created = True
        elif not group.invite_code_expires_at or group.invite_code_expires_at < now + timedelta(days=7):
            group.invite_code_expires_at = now + timedelta(days=30)
            group.save(update_fields=["invite_code_expires_at", "updated_at"])
        return group, created

    def _ensure_active_member(
        self, group: FamilyGroup, user: User, *, is_admin: bool = False
    ) -> FamilyMembership:
        membership, created = FamilyMembership.objects.get_or_create(
            family_group=group,
            user=user,
            defaults={
                "is_group_admin": is_admin,
                "status": FamilyMembership.Status.ACTIVE,
                "joined_at": timezone.now(),
            },
        )
        if not created:
            update_fields = []
            if membership.status != FamilyMembership.Status.ACTIVE:
                membership.status = FamilyMembership.Status.ACTIVE
                membership.joined_at = membership.joined_at or timezone.now()
                update_fields.extend(["status", "joined_at"])
            if is_admin and not membership.is_group_admin:
                membership.is_group_admin = True
                update_fields.append("is_group_admin")
            if update_fields:
                membership.save(update_fields=update_fields)
        return membership

    def _ensure_alias(
        self, group: FamilyGroup, owner: User, target_user: User, alias: str
    ) -> None:
        if owner.pk == target_user.pk:
            return
        MemberAlias.objects.update_or_create(
            family_group=group,
            owner=owner,
            target_user=target_user,
            defaults={"alias": alias},
        )

    def _ensure_latest_status(
        self,
        group: FamilyGroup,
        user: User,
        *,
        status: str,
        message: str,
        location_note: str,
        latitude: float,
        longitude: float,
        battery_level: int,
    ) -> bool:
        latest = (
            SafetyStatus.objects.filter(family_group=group, user=user)
            .order_by("-created_at")
            .first()
        )
        if latest and latest.status == status and latest.message == message:
            return False
        SafetyStatus.objects.create(
            family_group=group,
            user=user,
            status=status,
            message=message,
            location_note=location_note,
            latitude=latitude,
            longitude=longitude,
            battery_level=battery_level,
        )
        return True

    def _ensure_pending_invitation(
        self, group: FamilyGroup, invited_by: User, invited_user: User
    ) -> bool:
        if FamilyMembership.objects.filter(
            family_group=group,
            user=invited_user,
            status=FamilyMembership.Status.ACTIVE,
        ).exists():
            return False

        existing = FamilyInvitation.objects.filter(
            family_group=group,
            invited_user=invited_user,
            status=FamilyInvitation.Status.PENDING,
        ).first()
        expires_at = timezone.now() + timedelta(days=30)
        if existing is not None:
            if existing.expires_at < timezone.now() + timedelta(days=7):
                existing.expires_at = expires_at
                existing.save(update_fields=["expires_at", "updated_at"])
            return False

        FamilyInvitation.objects.create(
            family_group=group,
            invited_by=invited_by,
            invited_user=invited_user,
            status=FamilyInvitation.Status.PENDING,
            expires_at=expires_at,
        )
        return True

    @transaction.atomic
    def handle(self, *args, **options):
        budi = self._get_required_user("uji.warga@sigap.id")
        siti = self._get_required_user("keluarga.warga@sigap.id")
        ahmad = self._get_required_user("warga@sigap.id")
        dian = self._get_required_user("uji.petugas@sigap.id")

        created_users = 0
        members_by_email = {}
        for spec in DEMO_FAMILY_MEMBERS:
            user, created = self._ensure_citizen(spec)
            members_by_email[spec["email"]] = user
            created_users += int(created)

        ibu = members_by_email["ibu.santoso@sigap.id"]
        ayah = members_by_email["ayah.santoso@sigap.id"]
        nadia = members_by_email["nadia.santoso@sigap.id"]
        raka = members_by_email["raka.santoso@sigap.id"]

        # 1. Grup utama Budi (Budi sebagai admin)
        keluarga_santoso, g1_created = self._ensure_group(
            "Keluarga Besar Santoso", budi
        )
        self._ensure_active_member(keluarga_santoso, budi, is_admin=True)
        for member in (siti, ibu, ayah, nadia):
            self._ensure_active_member(keluarga_santoso, member, is_admin=False)

        self._ensure_alias(keluarga_santoso, budi, siti, "Adik (Siti)")
        self._ensure_alias(keluarga_santoso, budi, ibu, "Ibu")
        self._ensure_alias(keluarga_santoso, budi, ayah, "Ayah")
        self._ensure_alias(keluarga_santoso, budi, nadia, "Kakak (Nadia)")

        statuses_created = 0
        statuses_created += int(
            self._ensure_latest_status(
                keluarga_santoso,
                budi,
                status=SafetyStatus.Value.SAFE,
                message="Sudah berkumpul di titik aman Lapangan Imam Bonjol.",
                location_note="Lapangan Imam Bonjol, Padang Barat",
                latitude=-0.9481,
                longitude=100.3529,
                battery_level=88,
            )
        )
        statuses_created += int(
            self._ensure_latest_status(
                keluarga_santoso,
                siti,
                status=SafetyStatus.Value.SAFE,
                message="Aman di rumah Kuranji, memantau info BMKG.",
                location_note="Kuranji, Kota Padang",
                latitude=-0.9145,
                longitude=100.3935,
                battery_level=74,
            )
        )
        statuses_created += int(
            self._ensure_latest_status(
                keluarga_santoso,
                ibu,
                status=SafetyStatus.Value.SAFE,
                message="Sudah tiba di Shelter Tsunami Masjid Raya Sumbar bersama tetangga.",
                location_note="Masjid Raya Sumbar, Padang Utara",
                latitude=-0.9242,
                longitude=100.3624,
                battery_level=81,
            )
        )
        statuses_created += int(
            self._ensure_latest_status(
                keluarga_santoso,
                ayah,
                status=SafetyStatus.Value.NEED_HELP,
                message="Terjebak macet di Jl. Khatib Sulaiman, butuh info jalur evakuasi alternatif.",
                location_note="Jl. Khatib Sulaiman, Padang Utara",
                latitude=-0.9182,
                longitude=100.3596,
                battery_level=34,
            )
        )
        # Sengaja tidak memberi SafetyStatus untuk nadia agar UI menampilkan "Belum memberi kabar".

        sent_created = self._ensure_pending_invitation(keluarga_santoso, budi, raka)

        # 2. Grup kedua untuk multi-group selector (Ahmad sebagai admin, Budi anggota)
        warga_rt04, g2_created = self._ensure_group("Warga RT 04 Padang Barat", ahmad)
        self._ensure_active_member(warga_rt04, ahmad, is_admin=True)
        self._ensure_active_member(warga_rt04, budi, is_admin=False)
        self._ensure_active_member(warga_rt04, dian, is_admin=False)

        self._ensure_alias(warga_rt04, budi, ahmad, "Pak RT (Ahmad)")
        self._ensure_alias(warga_rt04, budi, dian, "Petugas BPBD")

        statuses_created += int(
            self._ensure_latest_status(
                warga_rt04,
                ahmad,
                status=SafetyStatus.Value.SAFE,
                message="Warga RT 04 sudah diarahkan ke Lapangan Imam Bonjol.",
                location_note="Padang Barat",
                latitude=-0.9485,
                longitude=100.3532,
                battery_level=92,
            )
        )
        statuses_created += int(
            self._ensure_latest_status(
                warga_rt04,
                budi,
                status=SafetyStatus.Value.SAFE,
                message="Saya bersama keluarga memantau dari titik kumpul.",
                location_note="Padang Barat",
                latitude=-0.9481,
                longitude=100.3529,
                battery_level=88,
            )
        )
        statuses_created += int(
            self._ensure_latest_status(
                warga_rt04,
                dian,
                status=SafetyStatus.Value.SAFE,
                message="Tim BPBD memantau jalur evakuasi Jl. Sudirman — kondisi lancar.",
                location_note="Kantor BPBD Kota Padang",
                latitude=-0.9145,
                longitude=100.3545,
                battery_level=95,
            )
        )

        # 3. Grup ketiga untuk undangan masuk (Undangan masuk -> Terima/Tolak di UI Budi)
        posko_unp, g3_created = self._ensure_group(
            "Posko Siaga UNP & Air Tawar", dian
        )
        self._ensure_active_member(posko_unp, dian, is_admin=True)
        incoming_created = self._ensure_pending_invitation(posko_unp, dian, budi)

        # 4. Lengkapi kelas DamageReport Budi dengan kasus minor terverifikasi
        _, report_created = DamageReport.objects.get_or_create(
            user=budi,
            client_report_id="demo_budi_minor_01",
            defaults={
                "latitude": -0.9478,
                "longitude": 100.3535,
                "damage_level": DamageReport.DamageLevel.MINOR,
                "confidence_score": 0.87,
                "description": (
                    "Retak rambut pada plesteran dinding teras rumah (non-struktural), "
                    "aman ditempati dengan pemantauan berkala."
                ),
                "is_verified_by_officer": True,
                "verified_by": dian,
                "verified_at": timezone.now(),
            },
        )

        self.stdout.write(
            self.style.SUCCESS(
                f"Seed Budi Santoso selesai: +{created_users} akun anggota, "
                f"grup baru (+{int(g1_created) + int(g2_created) + int(g3_created)}), "
                f"status baru (+{statuses_created}), undangan keluar baru (+{int(sent_created)}), "
                f"undangan masuk baru (+{int(incoming_created)}), "
                f"laporan minor baru (+{int(report_created)})."
            )
        )
