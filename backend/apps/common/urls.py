from django.urls import path

from apps.common.dashboard import DashboardView
from apps.common.views import HealthView
from apps.common.weather import WeatherView

app_name = "common"

urlpatterns = [
    path("weather/", WeatherView.as_view(), name="weather"),
    path("health/", HealthView.as_view(), name="health"),
    path("dashboard/", DashboardView.as_view(), name="dashboard"),
]
