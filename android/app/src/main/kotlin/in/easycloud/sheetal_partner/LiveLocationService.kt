package `in`.easycloud.sheetal_partner

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.os.Looper
import androidx.core.content.ContextCompat
import org.json.JSONObject
import java.io.BufferedReader
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.Executors

class LiveLocationService : Service(), LocationListener {
    private val executor = Executors.newSingleThreadExecutor()
    private var locationManager: LocationManager? = null
    private var lastPublishedAt = 0L
    private var lastLat = Double.NaN
    private var lastLng = Double.NaN

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            clearTracking()
            stopSelf()
            return START_NOT_STICKY
        }
        if (!isTrackingEnabled()) {
            stopSelf()
            return START_NOT_STICKY
        }
        startInForeground()
        startLocationUpdates()
        return START_STICKY
    }

    override fun onDestroy() {
        stopLocationUpdates()
        executor.shutdownNow()
        super.onDestroy()
    }

    override fun onLocationChanged(location: Location) {
        publish(location.latitude, location.longitude)
    }

    @Deprecated("Deprecated in Java")
    override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}

    override fun onProviderEnabled(provider: String) {}

    override fun onProviderDisabled(provider: String) {}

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
            .setContentTitle("Sheetal delivery in progress")
            .setContentText("Sharing live location with the customer")
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(pending)
            .setCategory(Notification.CATEGORY_SERVICE)
            .build()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIF_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION,
            )
        } else {
            startForeground(NOTIF_ID, notification)
        }
    }

    private fun startLocationUpdates() {
        if (!hasLocationPermission()) return
        val manager = getSystemService(LocationManager::class.java) ?: return
        locationManager = manager
        val looper = Looper.getMainLooper()
        try {
            if (manager.isProviderEnabled(LocationManager.GPS_PROVIDER)) {
                manager.requestLocationUpdates(
                    LocationManager.GPS_PROVIDER,
                    4000L,
                    8f,
                    this,
                    looper,
                )
            }
        } catch (_: SecurityException) {
        }
        try {
            if (manager.isProviderEnabled(LocationManager.NETWORK_PROVIDER)) {
                manager.requestLocationUpdates(
                    LocationManager.NETWORK_PROVIDER,
                    4000L,
                    8f,
                    this,
                    looper,
                )
            }
        } catch (_: SecurityException) {
        }
        val last = lastKnown(manager)
        if (last != null) publish(last.latitude, last.longitude)
    }

    private fun stopLocationUpdates() {
        try {
            locationManager?.removeUpdates(this)
        } catch (_: Exception) {
        }
        locationManager = null
    }

    private fun lastKnown(manager: LocationManager): Location? {
        if (!hasLocationPermission()) return null
        return try {
            manager.getLastKnownLocation(LocationManager.GPS_PROVIDER)
                ?: manager.getLastKnownLocation(LocationManager.NETWORK_PROVIDER)
        } catch (_: SecurityException) {
            null
        }
    }

    private fun publish(lat: Double, lng: Double) {
        val now = System.currentTimeMillis()
        val moved = lastLat.isNaN() ||
            distanceMeters(lastLat, lastLng, lat, lng) >= 8.0
        if (!moved && now - lastPublishedAt < 8000L) return
        lastLat = lat
        lastLng = lng
        lastPublishedAt = now
        executor.execute { upload(lat, lng) }
    }

    private fun upload(lat: Double, lng: Double) {
        val prefs = prefs()
        val driverId = prefs.getString(KEY_DRIVER_ID, null) ?: return
        val baseUrl = prefs.getString(KEY_URL, null)?.trimEnd('/') ?: return
        val anonKey = prefs.getString(KEY_ANON, null) ?: return
        var access = prefs.getString(KEY_ACCESS, null) ?: return
        val body = JSONObject()
            .put("latitude", lat)
            .put("longitude", lng)
            .put("updated_at", utcNow())
            .toString()
        var code = patchLocation(baseUrl, anonKey, access, driverId, body)
        if (code == 401) {
            val refreshed = refreshAccessToken(baseUrl, anonKey)
            if (refreshed != null) {
                access = refreshed
                code = patchLocation(baseUrl, anonKey, access, driverId, body)
            }
        }
    }

    private fun patchLocation(
        baseUrl: String,
        anonKey: String,
        access: String,
        driverId: String,
        body: String,
    ): Int {
        val url = URL("$baseUrl/rest/v1/drivers?id=eq.$driverId")
        val conn = (url.openConnection() as HttpURLConnection).apply {
            requestMethod = "PATCH"
            connectTimeout = 12000
            readTimeout = 12000
            doOutput = true
            setRequestProperty("apikey", anonKey)
            setRequestProperty("Authorization", "Bearer $access")
            setRequestProperty("Content-Type", "application/json")
            setRequestProperty("Prefer", "return=minimal")
        }
        return try {
            OutputStreamWriter(conn.outputStream).use { it.write(body) }
            conn.responseCode
        } catch (_: Exception) {
            -1
        } finally {
            conn.disconnect()
        }
    }

    private fun refreshAccessToken(baseUrl: String, anonKey: String): String? {
        val prefs = prefs()
        val refresh = prefs.getString(KEY_REFRESH, null) ?: return null
        val url = URL("$baseUrl/auth/v1/token?grant_type=refresh_token")
        val conn = (url.openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = 12000
            readTimeout = 12000
            doOutput = true
            setRequestProperty("apikey", anonKey)
            setRequestProperty("Content-Type", "application/json")
        }
        return try {
            OutputStreamWriter(conn.outputStream).use {
                it.write(JSONObject().put("refresh_token", refresh).toString())
            }
            if (conn.responseCode !in 200..299) return null
            val text = conn.inputStream.bufferedReader().use(BufferedReader::readText)
            val json = JSONObject(text)
            val access = json.optString("access_token")
            val nextRefresh = json.optString("refresh_token").ifBlank { refresh }
            if (access.isBlank()) return null
            prefs.edit()
                .putString(KEY_ACCESS, access)
                .putString(KEY_REFRESH, nextRefresh)
                .apply()
            access
        } catch (_: Exception) {
            null
        } finally {
            conn.disconnect()
        }
    }

    private fun hasLocationPermission(): Boolean {
        val fine = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.ACCESS_FINE_LOCATION,
        ) == PackageManager.PERMISSION_GRANTED
        val coarse = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.ACCESS_COARSE_LOCATION,
        ) == PackageManager.PERMISSION_GRANTED
        return fine || coarse
    }

    private fun isTrackingEnabled(): Boolean =
        prefs().getBoolean(KEY_TRACKING, false)

    private fun clearTracking() {
        prefs().edit().putBoolean(KEY_TRACKING, false).apply()
        stopLocationUpdates()
        stopForeground(STOP_FOREGROUND_REMOVE)
    }

    private fun prefs() = getSharedPreferences(PREFS, MODE_PRIVATE)

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Live delivery location",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "Keeps customer live tracking updated during a delivery"
            setSound(null, null)
            enableVibration(false)
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    companion object {
        const val ACTION_START = "in.easycloud.sheetal_partner.LIVE_LOCATION_START"
        const val ACTION_STOP = "in.easycloud.sheetal_partner.LIVE_LOCATION_STOP"
        const val PREFS = "sheetal_live_location"
        const val KEY_TRACKING = "tracking"
        const val KEY_DRIVER_ID = "driver_id"
        const val KEY_ACCESS = "access_token"
        const val KEY_REFRESH = "refresh_token"
        const val KEY_URL = "supabase_url"
        const val KEY_ANON = "anon_key"
        private const val CHANNEL_ID = "live_delivery_location"
        private const val NOTIF_ID = 71003

        fun utcNow(): String {
            val format = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US)
            format.timeZone = TimeZone.getTimeZone("UTC")
            return format.format(Date())
        }

        fun distanceMeters(
            lat1: Double,
            lng1: Double,
            lat2: Double,
            lng2: Double,
        ): Double {
            val earth = 6371000.0
            val dLat = Math.toRadians(lat2 - lat1)
            val dLng = Math.toRadians(lng2 - lng1)
            val a = Math.sin(dLat / 2) * Math.sin(dLat / 2) +
                Math.cos(Math.toRadians(lat1)) *
                Math.cos(Math.toRadians(lat2)) *
                Math.sin(dLng / 2) * Math.sin(dLng / 2)
            return 2 * earth * Math.asin(Math.sqrt(a))
        }
    }
}
