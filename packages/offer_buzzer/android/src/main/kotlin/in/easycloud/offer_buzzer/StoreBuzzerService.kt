package `in`.easycloud.offer_buzzer

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

class StoreBuzzerService : Service() {
    private var player: MediaPlayer? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        startInForeground()
        startLoop()
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        stopLoop()
        super.onDestroy()
    }

    private fun startInForeground() {
        ensureChannel()
        val launch = packageManager.getLaunchIntentForPackage(packageName)
        val pending = launch?.let {
            PendingIntent.getActivity(
                this,
                0,
                it,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notification = builder
            .setSmallIcon(applicationInfo.icon)
            .setContentTitle("New Sheetal delivery")
            .setContentText("Store buzzer ringing — open to accept")
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(pending)
            .setCategory(Notification.CATEGORY_ALARM)
            .build()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIF_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
            )
        } else {
            startForeground(NOTIF_ID, notification)
        }
    }

    private fun startLoop() {
        if (player?.isPlaying == true) return
        stopLoop()
        val resId = resources.getIdentifier("store_buzzer", "raw", packageName)
        if (resId == 0) return
        val uri = Uri.parse("android.resource://$packageName/$resId")
        try {
            player = MediaPlayer().apply {
                setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_ALARM)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build(),
                )
                setDataSource(this@StoreBuzzerService, uri)
                isLooping = true
                setVolume(1f, 1f)
                setWakeMode(this@StoreBuzzerService, PowerManager.PARTIAL_WAKE_LOCK)
                prepare()
                start()
            }
        } catch (_: Exception) {
            stopLoop()
        }
    }

    private fun stopLoop() {
        try {
            player?.stop()
        } catch (_: Exception) {
        }
        player?.release()
        player = null
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Delivery offer buzzer",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "Keeps the store buzzer looping for a waiting delivery offer"
            setSound(null, null)
            enableVibration(false)
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    companion object {
        const val ACTION_START = "in.easycloud.offer_buzzer.START"
        private const val CHANNEL_ID = "delivery_offers_buzzer_loop"
        private const val NOTIF_ID = 71002
    }
}
