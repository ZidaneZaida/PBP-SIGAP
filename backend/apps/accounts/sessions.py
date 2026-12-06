"""Utilitas manajemen sesi JWT untuk pencabutan token lintas perangkat."""

from rest_framework_simplejwt.token_blacklist.models import (
    BlacklistedToken,
    OutstandingToken,
)


def revoke_all_refresh_tokens(user):
    """Mem-blacklist seluruh refresh token aktif milik pengguna.

    Dipanggil setelah perubahan/reset kata sandi maupun penghapusan akun
    agar sesi di perangkat lain tidak dapat memperbarui access token lagi.
    Mengembalikan jumlah token yang baru diblacklist.
    """
    revoked = 0
    for token in OutstandingToken.objects.filter(user=user):
        _, created = BlacklistedToken.objects.get_or_create(token=token)
        if created:
            revoked += 1
    return revoked

