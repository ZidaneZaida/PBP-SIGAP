"""Halaman web publik: kebijakan privasi, syarat & ketentuan, dan hapus akun."""

from django.conf import settings
from django.views.generic import TemplateView


class LegalPageView(TemplateView):
    """Halaman legal statis; kontak diambil dari env agar bisa diganti tanpa ubah kode."""

    def get_context_data(self, **kwargs):
        context = super().get_context_data(**kwargs)
        context.update(
            contact_name=settings.LEGAL_CONTACT_NAME,
            contact_email=settings.LEGAL_CONTACT_EMAIL,
            effective_date=settings.LEGAL_EFFECTIVE_DATE,
        )
        return context
