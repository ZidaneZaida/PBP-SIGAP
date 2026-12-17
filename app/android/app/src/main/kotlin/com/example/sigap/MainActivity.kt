package com.example.sigap

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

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

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            ALERT_CHANNEL,
        ).setMethodCallHandler { call, result ->
            if (call.method == "showAlertNotification") {
                val title = call.argument<String>("title") ?: "Peringatan SIGAP"
                val body = call.argument<String>("body") ?: ""
                showForegroundNotification(title, body)
                result.success(true)
            } else {
                result.notImplemented()
            }
        }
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
            vibrationPattern = longArrayOf(0, 400, 200, 400, 200, 500)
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
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        }
        manager.createNotificationChannel(channel)
    }

    /** Menampilkan notifikasi heads-up sistem ketika push FCM tiba saat aplikasi terbuka. */
    private fun showForegroundNotification(title: String, body: String) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        ensureEmergencyChannel()
        val manager = getSystemService(NotificationManager::class.java) ?: return
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pendingFlags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val pendingIntent = PendingIntent.getActivity(this, 0, launchIntent, pendingFlags)

        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            Notification.Builder(this)
                .setPriority(Notification.PRIORITY_HIGH)
                .setSound(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION))
        }

        val notification = builder
            .setSmallIcon(android.R.drawable.ic_dialog_alert)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setAutoCancel(true)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setCategory(Notification.CATEGORY_ALARM)
            .setContentIntent(pendingIntent)
            .build()

        manager.notify((System.currentTimeMillis() % 100000).toInt(), notification)
    }

    private companion object {
        /** Harus sama dengan `default_notification_channel_id` di manifest. */
        const val CHANNEL_ID = "sigap_alert"
        const val ALERT_CHANNEL = "id.sigap/alerts"
    }
}
