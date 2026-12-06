package com.example.sigap

import android.app.NotificationChannel
import android.app.NotificationManager
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

/**
 * Aktivitas utama SIGAP.
 *
 * Sebelum Flutter tampil, aktivitas ini menyiapkan channel notifikasi darurat
 * `sigap_alert`. Channel ini wajib ada lebih dulu: pesan FCM yang menunjuk
 * `channel_id` tak dikenal akan jatuh ke channel default dan kehilangan bunyi
 * serta pop-up heads-up — persis yang tidak boleh terjadi pada peringatan gempa.
 * Nama channel disamakan dengan `AndroidNotification(channel_id=...)` di
 * `backend/apps/notifications/fcm.py` dan meta-data di `AndroidManifest.xml`.
 */
class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        ensureEmergencyChannel()
    }

    /** Membuat channel `sigap_alert` bila belum ada. Aman dipanggil berulang. */
    private fun ensureEmergencyChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return

        val manager = getSystemService(NotificationManager::class.java) ?: return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Peringatan Darurat SIGAP",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Peringatan gempa dan tsunami dari SIGAP (sumber BMKG)."
            enableVibration(true)
            enableLights(true)
            setSound(
                RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION),
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build(),
            )
            // Pesan tetap terlihat saat layar terkunci maupun mode DND berbasis
            // prioritas; jam alarm gempa tidak boleh disembunyikan sistem.
            lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
        }
        manager.createNotificationChannel(channel)
    }

    private companion object {
        /** Harus sama dengan `default_notification_channel_id` di manifest. */
        const val CHANNEL_ID = "sigap_alert"
    }
}
