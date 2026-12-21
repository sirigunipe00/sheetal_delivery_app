package `in`.easycloud.sheetal_partner

import android.app.NotificationChannel
import android.app.NotificationManager
import android.media.AudioAttributes
import android.net.Uri
import android.content.Intent
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createDeliveryOfferChannels()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "in.easycloud.sheetal_partner/live_location",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    val args = call.arguments as? Map<*, *>
                    if (args == null) {
                        result.error("bad_args", "Missing live location args", null)
                        return@setMethodCallHandler
                    }
                    getSharedPreferences(LiveLocationService.PREFS, MODE_PRIVATE)
                        .edit()
                        .putBoolean(LiveLocationService.KEY_TRACKING, true)
                        .putString(
                            LiveLocationService.KEY_DRIVER_ID,
                            args["driverId"]?.toString(),
                        )
                        .putString(
                            LiveLocationService.KEY_ACCESS,
                            args["accessToken"]?.toString(),
                        )
                        .putString(
                            LiveLocationService.KEY_REFRESH,
                            args["refreshToken"]?.toString(),
                        )
                        .putString(
                            LiveLocationService.KEY_URL,
                            args["supabaseUrl"]?.toString(),
                        )
                        .putString(
                            LiveLocationService.KEY_ANON,
                            args["anonKey"]?.toString(),
                        )
                        .apply()
                    val intent = Intent(this, LiveLocationService::class.java)
                        .setAction(LiveLocationService.ACTION_START)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        startForegroundService(intent)
                    } else {
                        startService(intent)
                    }
                    result.success(null)
                }
                "stop" -> {
                    getSharedPreferences(LiveLocationService.PREFS, MODE_PRIVATE)
                        .edit()
                        .putBoolean(LiveLocationService.KEY_TRACKING, false)
                        .remove(LiveLocationService.KEY_ACCESS)
                        .remove(LiveLocationService.KEY_REFRESH)
                        .apply()
                    stopService(Intent(this, LiveLocationService::class.java))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun createDeliveryOfferChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return

        val buzzerAttrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ALARM)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val buzzerUri = Uri.parse("android.resource://$packageName/${R.raw.store_buzzer}")

        // New id: Android never changes sound on an existing channel.
        val alert = NotificationChannel(
            "delivery_offers_buzzer",
            "Delivery offers",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Store buzzer alerts for new nearby delivery requests"
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 600, 400, 600, 400, 800)
            setSound(buzzerUri, buzzerAttrs)
            setBypassDnd(true)
            lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
        }

        val legacy = NotificationChannel(
            "delivery_offers",
            "Delivery offers (legacy)",
            NotificationManager.IMPORTANCE_NONE,
        ).apply {
            description = "Muted — use Delivery offers instead"
            enableVibration(false)
            setSound(null, null)
        }

        val previousAlert = NotificationChannel(
            "delivery_offers_alert",
            "Delivery offers (alert)",
            NotificationManager.IMPORTANCE_NONE,
        ).apply {
            description = "Muted — use Delivery offers instead"
            enableVibration(false)
            setSound(null, null)
        }

        manager.createNotificationChannel(alert)
        manager.createNotificationChannel(legacy)
        manager.createNotificationChannel(previousAlert)
    }
}
