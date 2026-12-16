from datetime import timedelta
from unittest.mock import Mock, patch

from django.contrib.admin.sites import AdminSite
from django.core.cache import cache
from django.test import RequestFactory, TestCase
from django.utils import timezone
from rest_framework.test import APIClient

from apps.accounts.models import User
from apps.alerts.admin import AlertAdmin
from apps.alerts.models import Alert
from apps.alerts.services import is_emergency_alert, latest_active_alert


def make_bmkg_payload(minutes_ago=10, magnitude="5.8"):
    """Buat payload BMKG sintetis relatif terhadap waktu sekarang."""
    dt = (timezone.now() - timedelta(minutes=minutes_ago)).isoformat()
    return {
        "Infogempa": {
            "gempa": [
                {
                    "Tanggal": "Hari ini",
                    "Jam": "12:38:59 WIB",
                    "DateTime": dt,
                    "Coordinates": "-0.95,100.35",
                    "Magnitude": str(magnitude),
                    "Kedalaman": "10 km",
                    "Wilayah": "24 km Barat Daya Kota Padang",
                    "Potensi": "Tidak berpotensi tsunami",
                    "Dirasakan": "III-IV Padang",
                },
                {
                    "Tanggal": "Hari ini",
                    "Jam": "10:00:00 WIB",
                    "DateTime": (timezone.now() - timedelta(hours=2)).isoformat(),
                    "Coordinates": "4.79,96.20",
                    "Magnitude": "4.1",
                    "Kedalaman": "6 km",
                    "Wilayah": "Pidie Jaya, Aceh",
                    "Dirasakan": "",
                },
            ]
        }
    }


class _FakeResponse:
    def __init__(self, payload):
        self._payload = payload

    def raise_for_status(self):
        return None

    def json(self):
        return self._payload


class AlertSyncTest(TestCase):
    def setUp(self):
        cache.clear()
        self.client = APIClient()

    @patch("apps.alerts.services.requests.get")
    def test_gempa_besar_memicu_mode_darurat(self, mock_get):
        mock_get.return_value = _FakeResponse(make_bmkg_payload(minutes_ago=10))
        response = self.client.get("/api/alerts/latest/")
        body = response.json()["data"]
        self.assertTrue(body["is_emergency"])
        self.assertIsNotNone(body["alert"]["expires_at"])

    @patch("apps.alerts.services.requests.get")
    def test_gempa_kecil_tidak_memicu_mode_darurat(self, mock_get):
        payload = make_bmkg_payload(minutes_ago=10, magnitude="4.2")
        mock_get.return_value = _FakeResponse(payload)
        response = self.client.get("/api/alerts/latest/")
        body = response.json()["data"]
        self.assertFalse(body["is_emergency"])
        self.assertIsNone(body["alert"])
        saved = Alert.objects.get(is_from_bmkg=True)
        self.assertEqual(saved.status, Alert.Status.EXPIRED)

        history = self.client.get("/api/alerts/?status=all&days=30")
        self.assertEqual(history.status_code, 200)
        self.assertEqual(len(history.json()["results"]), 1)

    @patch("apps.alerts.services.requests.get")
    def test_gempa_bmkg_lama_dalam_30_hari_tidak_memicu_mode_darurat(self, mock_get):
        payload = make_bmkg_payload(minutes_ago=5 * 24 * 60, magnitude="5.8")
        mock_get.return_value = _FakeResponse(payload)
        latest = self.client.get("/api/alerts/latest/").json()["data"]
        self.assertFalse(latest["is_emergency"])
        self.assertIsNone(latest["alert"])

        active_list = self.client.get("/api/alerts/?status=active").json()["results"]
        self.assertEqual(active_list, [])

        history = self.client.get("/api/alerts/?status=all&days=30").json()["results"]
        self.assertEqual(len(history), 1)

    def test_gempa_aktif_lebih_dari_2_jam_tidak_memicu_mode_darurat(self):
        now = timezone.now()
        stale = Alert.objects.create(
            disaster_type=Alert.DisasterType.EARTHQUAKE,
            title="Gempa 4 jam lalu",
            affected_area="Padang",
            status=Alert.Status.ACTIVE,
            magnitude=5.8,
            published_at=now - timedelta(hours=4),
            expires_at=now + timedelta(hours=2),
        )
        self.assertFalse(is_emergency_alert(stale))
        self.assertIsNone(latest_active_alert())

    def test_peringatan_kedaluwarsa_diabaikan(self):
        now = timezone.now()
        Alert.objects.create(
            disaster_type=Alert.DisasterType.FLOOD,
            title="Banjir lama",
            affected_area="Padang",
            status=Alert.Status.ACTIVE,
            published_at=now - timedelta(hours=5),
            expires_at=now - timedelta(hours=1),
        )
        self.assertIsNone(latest_active_alert())

    @patch("apps.alerts.services.requests.get")
    def test_hanya_gempa_dekat_padang_yang_disimpan(self, mock_get):
        mock_get.return_value = _FakeResponse(make_bmkg_payload(minutes_ago=10))

        response = self.client.get("/api/alerts/latest/")
        self.assertEqual(response.status_code, 200, response.content)

        self.assertEqual(Alert.objects.filter(is_from_bmkg=True).count(), 1)
        alert = Alert.objects.first()
        self.assertIsNone(alert.severity)
        self.assertEqual(alert.disaster_type, "earthquake")

        body = response.json()["data"]
        self.assertIsNotNone(body["alert"])

    @patch("apps.alerts.services.requests.get")
    def test_request_kedua_memakai_cache(self, mock_get):
        mock_get.return_value = _FakeResponse(make_bmkg_payload(minutes_ago=10))
        self.client.get("/api/alerts/latest/")
        self.client.get("/api/alerts/latest/")
        self.assertEqual(mock_get.call_count, 1)

    @patch("apps.alerts.services.requests.get")
    def test_bmkg_error_tidak_menggagalkan_request(self, mock_get):
        import requests

        mock_get.side_effect = requests.RequestException("timeout")
        response = self.client.get("/api/alerts/latest/")
        self.assertEqual(response.status_code, 200)
        self.assertIsNone(response.json()["data"]["alert"])


class AlertPermissionTest(TestCase):
    def setUp(self):
        self.client = APIClient()
        self.citizen = User.objects.create_user(
            email="warga@example.com", password="SandiSigap2026"
        )
        self.officer = User.objects.create_user(
            email="petugas@example.com", password="SandiSigap2026", role="officer"
        )
        self.payload = {
            "disaster_type": "flood",
            "title": "Banjir Alai",
            "description": "Banjir 50 cm di Alai.",
            "severity": "waspada",
            "affected_area": "Alai, Padang Utara",
        }

    def test_warga_tidak_boleh_membuat_alert(self):
        self.client.force_authenticate(self.citizen)
        response = self.client.post("/api/officer/alerts/", self.payload, format="json")
        self.assertEqual(response.status_code, 403)

    def test_officer_dapat_membuat_alert(self):
        self.client.force_authenticate(self.officer)
        response = self.client.post("/api/officer/alerts/", self.payload, format="json")
        self.assertEqual(response.status_code, 201, response.content)
        self.assertEqual(response.json()["data"]["status"], "active")


class AlertHistoryWindowTest(TestCase):
    """Jendela riwayat `days` untuk tab Peringatan (target 30 hari)."""

    def setUp(self):
        self.client = APIClient()
        now = timezone.now()
        self.recent = self._alert("Gempa baru", now - timedelta(days=3))
        self.old = self._alert("Gempa lama", now - timedelta(days=90))

    def _alert(self, title, published_at):
        return Alert.objects.create(
            disaster_type=Alert.DisasterType.EARTHQUAKE,
            title=title,
            affected_area="Kota Padang",
            published_at=published_at,
            status=Alert.Status.EXPIRED,
        )

    def _titles(self, response):
        return [item["title"] for item in response.json()["results"]]

    def test_days_membatasi_riwayat(self):
        response = self.client.get("/api/alerts/?status=all&days=30")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(self._titles(response), ["Gempa baru"])

    def test_days_tidak_diberikan_mengembalikan_semua(self):
        response = self.client.get("/api/alerts/?status=all")
        self.assertEqual(response.status_code, 200)
        self.assertIn("Gempa lama", self._titles(response))

    def test_days_tidak_valid_diabaikan(self):
        for raw in ("abc", "0", "1000", "-5"):
            response = self.client.get(f"/api/alerts/?status=all&days={raw}")
            self.assertEqual(response.status_code, 200)
            self.assertIn("Gempa lama", self._titles(response), raw)

    def test_riwayat_kosong_bukan_error(self):
        response = self.client.get("/api/alerts/?status=all&days=1")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()["results"], [])

    def test_hanya_peringatan_berstatus_masih_berlaku(self):
        Alert.objects.create(
            disaster_type=Alert.DisasterType.EARTHQUAKE,
            title="Gempa aktif",
            affected_area="Kota Padang",
            published_at=timezone.now(),
            status=Alert.Status.ACTIVE,
        )
        response = self.client.get("/api/alerts/?status=active")
        self.assertEqual(self._titles(response), ["Gempa aktif"])

    @patch("apps.alerts.admin._push_alert", return_value=3)
    def test_admin_action_kirim_push_fcm(self, mock_push):
        """Aksi AlertAdmin.kirim_push_fcm memanggil _push_alert dan memberi pesan hasil."""
        alert = Alert.objects.create(
            disaster_type=Alert.DisasterType.EARTHQUAKE,
            title="Uji Push Admin",
            affected_area="Kota Padang",
            published_at=timezone.now(),
            status=Alert.Status.ACTIVE,
        )
        admin_instance = AlertAdmin(Alert, AdminSite())
        admin_instance.message_user = Mock()
        req = RequestFactory().post("/admin/alerts/alert/")
        admin_instance.kirim_push_fcm(req, Alert.objects.filter(pk=alert.pk))

        mock_push.assert_called_once_with(alert)
        admin_instance.message_user.assert_called_once()
        self.assertIn("3 pesan", admin_instance.message_user.call_args.args[1])


class OfficerPanelViewTest(TestCase):
    """Uji Panel Petugas mandiri (/panel-petugas/) untuk demo & kontrol push FCM."""

    def setUp(self):
        self.citizen = User.objects.create_user(
            email="warga.panel@sigap.test",
            password="Password123!",
            full_name="Warga Biasa",
            role=User.Role.CITIZEN,
        )
        self.officer = User.objects.create_user(
            email="petugas.panel@sigap.test",
            password="Password123!",
            full_name="Petugas SIGAP",
            role=User.Role.OFFICER,
            is_staff=True,
        )

    def test_halaman_panel_petugas_tampil_dan_menolak_warga(self):
        res_anon = self.client.get("/panel-petugas/")
        self.assertEqual(res_anon.status_code, 200)
        self.assertContains(res_anon, "Masuk ke Panel Petugas")

        self.client.force_login(self.citizen)
        res_citizen = self.client.post("/panel-petugas/", {"action": "quick_drill"})
        self.assertEqual(res_citizen.status_code, 403)
        self.assertEqual(Alert.objects.count(), 0)

    @patch("apps.alerts.web_views._push_alert", return_value=2)
    def test_officer_login_kirim_latihan_resend_create_dan_expire(self, mock_push):
        login_res = self.client.post(
            "/panel-petugas/",
            {
                "action": "login",
                "email": "petugas.panel@sigap.test",
                "password": "Password123!",
            },
        )
        self.assertEqual(login_res.status_code, 302)

        drill_res = self.client.post("/panel-petugas/", {"action": "quick_drill"})
        self.assertEqual(drill_res.status_code, 302)
        alert = Alert.objects.get()
        self.assertIn("[LATIHAN]", alert.title)
        mock_push.assert_called_once_with(alert)

        resend_res = self.client.post(
            "/panel-petugas/", {"action": "resend", "alert_id": str(alert.id)}
        )
        self.assertEqual(resend_res.status_code, 302)
        self.assertEqual(mock_push.call_count, 2)

        expire_res = self.client.post(
            "/panel-petugas/", {"action": "expire", "alert_id": str(alert.id)}
        )
        self.assertEqual(expire_res.status_code, 302)
        alert.refresh_from_db()
        self.assertEqual(alert.status, Alert.Status.EXPIRED)

        bad_create = self.client.post(
            "/panel-petugas/",
            {
                "action": "create",
                "title": "Uji",
                "description": "Isi",
                "disaster_type": Alert.DisasterType.EARTHQUAKE,
                "severity": Alert.Severity.AWAS,
                "minutes": "0",
            },
        )
        self.assertEqual(bad_create.status_code, 400)
