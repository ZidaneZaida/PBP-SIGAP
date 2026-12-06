from datetime import timedelta
from types import SimpleNamespace
from unittest.mock import patch

from django.test import SimpleTestCase
from django.utils import timezone

from apps.notifications.fcm import send_to_tokens


class AlertPushTest(SimpleTestCase):
    @patch("firebase_admin.messaging.send_each_for_multicast")
    @patch("apps.notifications.fcm._firebase_app", return_value=object())
    def test_batch_and_expiry(self, _app, send):
        now = timezone.now()
        send.side_effect = lambda message: SimpleNamespace(
            success_count=len(message.tokens), responses=[]
        )
        tokens = [str(i) for i in range(501)] + ["0"]
        with patch("apps.notifications.fcm.timezone.now", return_value=now):
            self.assertEqual(send_to_tokens(tokens, "UJI", "UJI", expires_at=now), 0)
            send.assert_not_called()
            self.assertEqual(
                send_to_tokens(tokens, "UJI", "UJI", expires_at=now + timedelta(seconds=30)), 501
            )
        self.assertEqual([len(c.args[0].tokens) for c in send.call_args_list], [500, 1])
        for call in send.call_args_list:
            self.assertEqual(call.args[0].webpush.headers["TTL"], "30")
            self.assertEqual(call.args[0].android.ttl, timedelta(seconds=30))
            # Channel + prioritas tinggi wajib agar notifikasi muncul sebagai
            # heads-up dan memakai channel yang dideklarasikan di AndroidManifest.
            self.assertEqual(call.args[0].android.notification.channel_id, "sigap_alert")
            self.assertEqual(call.args[0].android.priority, "high")
