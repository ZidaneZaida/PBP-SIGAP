"""URL root SIGAP."""

from django.contrib import admin
from django.http import JsonResponse
from django.urls import include, path

from apps.accounts.web_views import PasswordResetPageView
from apps.alerts.web_views import OfficerPanelView
from apps.common.web_views import LegalPageView

urlpatterns = [
    path("admin/", admin.site.urls),
    path("panel-petugas/", OfficerPanelView.as_view(), name="officer-panel"),
    path("reset-password/", PasswordResetPageView.as_view(), name="password-reset-page"),
    path(
        "privacy/",
        LegalPageView.as_view(template_name="common/privacy_policy.html"),
        name="privacy-policy",
    ),
    path("terms/", LegalPageView.as_view(template_name="common/terms.html"), name="terms"),
    path(
        "account-deletion/",
        LegalPageView.as_view(template_name="common/account_deletion.html"),
        name="account-deletion",
    ),
    path("api/", include("apps.common.urls")),
    path("api/", include("apps.accounts.urls")),
    path("api/", include("apps.alerts.urls")),
    path("api/", include("apps.news.urls")),
    path("api/", include("apps.map.urls")),
    path("api/", include("apps.guides.urls")),
    path("api/", include("apps.family.urls")),
    path("api/", include("apps.damage_assessment.urls")),
]

admin.site.site_header = "SIGAP — Siaga Bencana Kota Padang"
admin.site.site_title = "SIGAP Admin"


def handler404(request, exception):
    return JsonResponse(
        {"status": "error", "code": "NOT_FOUND", "message": "Endpoint tidak ditemukan."},
        status=404,
    )


def handler500(request):
    return JsonResponse(
        {
            "status": "error",
            "code": "SERVER_ERROR",
            "message": "Terjadi kesalahan pada server.",
        },
        status=500,
    )
