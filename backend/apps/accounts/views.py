"""Endpoint autentikasi & profil."""

import uuid as uuid_lib

from django.db import transaction
from rest_framework.permissions import AllowAny, IsAuthenticated
from rest_framework.views import APIView
from rest_framework_simplejwt.tokens import RefreshToken
from rest_framework_simplejwt.views import TokenRefreshView

from apps.accounts.models import DeviceToken, UserProfile
from apps.accounts.serializers import (
    ChangePasswordSerializer,
    DeleteAccountSerializer,
    DeviceTokenSerializer,
    LoginSerializer,
    MeUpdateSerializer,
    PasswordResetConfirmSerializer,
    PasswordResetRequestSerializer,
    PreferencesSerializer,
    RegisterSerializer,
    UserSerializer,
)
from apps.accounts.services import send_password_reset_email, upload_avatar
from apps.accounts.sessions import revoke_all_refresh_tokens
from apps.common.responses import ok
from apps.common.throttling import FlexibleScopedRateThrottle
from apps.family.models import FamilyInvitation, FamilyMembership, MemberAlias


def _tokens_for(user):
    refresh = RefreshToken.for_user(user)
    return {"access": str(refresh.access_token), "refresh": str(refresh)}


def _auth_payload(user):
    return {"user": UserSerializer(user).data, "tokens": _tokens_for(user)}


class RegisterView(APIView):
    permission_classes = [AllowAny]
    throttle_classes = [FlexibleScopedRateThrottle]
    throttle_scope = "register"

    def post(self, request):
        serializer = RegisterSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        user = serializer.save()
        return ok(_auth_payload(user), "Akun berhasil dibuat", status_code=201)


class LoginView(APIView):
    permission_classes = [AllowAny]
    throttle_classes = [FlexibleScopedRateThrottle]
    throttle_scope = "login"

    def post(self, request):
        serializer = LoginSerializer(data=request.data, context={"request": request})
        serializer.is_valid(raise_exception=True)
        return ok(_auth_payload(serializer.validated_data["user"]))


class LogoutView(APIView):
    permission_classes = [IsAuthenticated]

    def post(self, request):
        token = request.data.get("refresh")
        if token:
            try:
                RefreshToken(token).blacklist()
            except Exception:
                pass
        return ok(message="Logout berhasil")


class MeView(APIView):
    """Endpoint baca, ubah profil, dan hapus akun pengguna terautentikasi."""

    permission_classes = [IsAuthenticated]

    def get_throttles(self):
        """Menerapkan throttle khusus hanya pada aksi penghapusan akun."""
        if self.request.method == "DELETE":
            self.throttle_scope = "account_delete"
            return [FlexibleScopedRateThrottle()]
        return super().get_throttles()

    def get(self, request):
        return ok(UserSerializer(request.user).data)

    def patch(self, request):
        serializer = MeUpdateSerializer(
            instance=request.user, data=request.data, partial=True
        )
        serializer.is_valid(raise_exception=True)
        serializer.save()
        return ok(UserSerializer(request.user).data, "Profil diperbarui")

    def delete(self, request):
        """Menghapus/menganonimkan akun setelah re-autentikasi kata sandi."""
        serializer = DeleteAccountSerializer(
            data=request.data, context={"request": request}
        )
        serializer.is_valid(raise_exception=True)

        user = request.user
        with transaction.atomic():
            revoke_all_refresh_tokens(user)

            # Bersihkan keanggotaan keluarga tanpa meninggalkan grup yatim.
            for membership in list(
                user.family_memberships.select_related("family_group")
            ):
                group = membership.family_group
                membership.delete()
                remaining_active = group.memberships.filter(
                    status=FamilyMembership.Status.ACTIVE
                ).order_by("joined_at", "requested_at")
                if not remaining_active.exists():
                    group.delete()
                elif not remaining_active.filter(is_group_admin=True).exists():
                    successor = remaining_active.first()
                    successor.is_group_admin = True
                    successor.save(update_fields=["is_group_admin"])

            FamilyInvitation.objects.filter(
                status=FamilyInvitation.Status.PENDING,
                invited_user=user,
            ).update(status=FamilyInvitation.Status.CANCELLED)
            FamilyInvitation.objects.filter(
                status=FamilyInvitation.Status.PENDING,
                invited_by=user,
            ).update(status=FamilyInvitation.Status.CANCELLED)
            MemberAlias.objects.filter(owner=user).delete()
            MemberAlias.objects.filter(target_user=user).delete()

            profile, _ = UserProfile.objects.get_or_create(user=user)
            profile.photo_url = ""
            profile.phone = ""
            profile.address_note = ""
            profile.save(update_fields=["photo_url", "phone", "address_note"])

            user.device_tokens.all().delete()
            user.email = f"deleted-{uuid_lib.uuid4().hex}@sigap.invalid"
            user.full_name = "Pengguna Dihapus"
            user.is_active = False
            user.set_unusable_password()
            user.save(update_fields=["email", "full_name", "is_active", "password"])
        return ok(message="Akun dihapus")


class UploadPhotoView(APIView):
    permission_classes = [IsAuthenticated]

    def post(self, request):
        file = request.FILES.get("photo")
        if not file:
            return ok(message="Field 'photo' wajib diisi.", status_code=400)
        url = upload_avatar(request.user, file)
        profile, _ = UserProfile.objects.get_or_create(user=request.user)
        profile.photo_url = url
        profile.save(update_fields=["photo_url"])
        return ok({"photo_url": url})


class PreferencesView(APIView):
    permission_classes = [IsAuthenticated]

    def get(self, request):
        profile, _ = UserProfile.objects.get_or_create(user=request.user)
        return ok(PreferencesSerializer(profile).data)

    def patch(self, request):
        profile, _ = UserProfile.objects.get_or_create(user=request.user)
        serializer = PreferencesSerializer(profile, data=request.data, partial=True)
        serializer.is_valid(raise_exception=True)
        serializer.save()
        return ok(serializer.data, "Preferensi disimpan")


class DeviceTokenView(APIView):
    permission_classes = [IsAuthenticated]

    def post(self, request):
        serializer = DeviceTokenSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        DeviceToken.objects.update_or_create(
            fcm_token=serializer.validated_data["fcm_token"],
            defaults={
                "user": request.user,
                "platform": serializer.validated_data["platform"],
            },
        )
        return ok(message="Token perangkat terdaftar", status_code=201)

    def delete(self, request):
        token = request.data.get("fcm_token")
        if token:
            DeviceToken.objects.filter(user=request.user, fcm_token=token).delete()
        return ok(message="Token perangkat dihapus")


class PasswordResetRequestView(APIView):
    permission_classes = [AllowAny]
    throttle_classes = [FlexibleScopedRateThrottle]
    throttle_scope = "password_reset"

    def post(self, request):
        serializer = PasswordResetRequestSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        from apps.accounts.models import User

        user = User.objects.filter(
            email=serializer.validated_data["email"].lower(), is_active=True
        ).first()
        if user:
            send_password_reset_email(user)
        return ok(message="Jika email terdaftar, tautan reset telah dikirim.")


class PasswordResetConfirmView(APIView):
    """Konfirmasi reset kata sandi dari API dan cabut seluruh sesi lama."""

    permission_classes = [AllowAny]
    throttle_classes = [FlexibleScopedRateThrottle]
    throttle_scope = "password_reset_confirm"

    def post(self, request):
        serializer = PasswordResetConfirmSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        user = serializer.save()
        revoke_all_refresh_tokens(user)
        return ok(message="Kata sandi berhasil diubah")


class PasswordChangeView(APIView):
    """Mengubah kata sandi akun terautentikasi dan mencabut sesi perangkat lain."""

    permission_classes = [IsAuthenticated]
    throttle_classes = [FlexibleScopedRateThrottle]
    throttle_scope = "password_change"

    def post(self, request):
        serializer = ChangePasswordSerializer(
            data=request.data, context={"request": request}
        )
        serializer.is_valid(raise_exception=True)
        user = serializer.save()
        revoke_all_refresh_tokens(user)
        tokens = _tokens_for(user)
        return ok({"tokens": tokens}, "Kata sandi diperbarui")


class RefreshView(TokenRefreshView):
    permission_classes = [AllowAny]
