package com.motoodo.app

import android.Manifest
import android.app.*
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.*
import android.location.Location
import android.os.*
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import com.google.android.gms.location.*
import io.flutter.plugin.common.EventChannel
import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.*

class TelemetryService : Service(), SensorEventListener {
    companion object {
        var sink: EventChannel.EventSink? = null
        @Volatile
        var isAlive: Boolean = false
    }

    private val handler = Handler(Looper.getMainLooper())
    private val prefs by lazy { getSharedPreferences("odo", 0) }
    private val fused by lazy { LocationServices.getFusedLocationProviderClient(this) }
    private val sensors by lazy { getSystemService(SENSOR_SERVICE) as SensorManager }
    private var wake: PowerManager.WakeLock? = null
    private var previous: Location? = null
    private var speed = 0.0
    private var heading = 0.0
    private var accuracy = -1.0
    private var distance = 0.0
    private var top = 0.0
    private var lean = 0.0
    private var force = 0.0
    private var gyroTime = 0L
    private var started = 0L
    private var lastFix = 0L
    private var lastWidgetPushMs = 0L
    private var lastWidgetDistance = 0.0
    private var running = false
    private var paused = false
    private var aborting = false
    private var route = JSONArray()
    private val gravity = DoubleArray(3)

    private val callback = object : LocationCallback() {
        override fun onLocationResult(result: LocationResult) {
            result.locations.forEach { accept(it) }
        }
    }

    private val ticker = object : Runnable {
        override fun run() {
            if (!running) return
            if (SystemClock.elapsedRealtime() - lastFix > 5000) {
                speed = 0.0
                accuracy = -1.0
            }
            val elapsedSec = max(1.0, (System.currentTimeMillis() - started) / 1000.0)
            sink?.success(
                mapOf(
                    "speed" to (if (paused) 0.0 else speed),
                    "heading" to heading,
                    "accuracy" to accuracy,
                    "total" to prefs.getFloat("total", 0f).toDouble(),
                    "tripA" to prefs.getFloat("tripA", 0f).toDouble(),
                    "tripB" to prefs.getFloat("tripB", 0f).toDouble(),
                    "activeDistance" to distance,
                    "elapsedMs" to max(0L, System.currentTimeMillis() - started),
                    "lean" to lean,
                    "g" to force,
                    "top" to top,
                    "average" to (distance / elapsedSec * 3.6),
                    "running" to true,
                    "paused" to paused
                )
            )
            handler.postDelayed(this, 100)
        }
    }

    private val checkpoint = object : Runnable {
        override fun run() {
            if (!running) return
            saveActive()
            maybeRefreshWidgets()
            handler.postDelayed(this, 3000)
        }
    }

    private fun maybeRefreshWidgets(force: Boolean = false) {
        val now = SystemClock.elapsedRealtime()
        if (force ||
            abs(distance - lastWidgetDistance) >= 50.0 ||
            now - lastWidgetPushMs >= 15000L
        ) {
            lastWidgetDistance = distance
            lastWidgetPushMs = now
            OdoWidgetUpdater.updateAllWidgets(this)
        }
    }

    private fun saveActive() {
        if (started == 0L || aborting) return
        prefs.edit()
            .putLong("activeStart", started)
            .putBoolean("activePaused", paused)
            .putString("activeRoute", route.toString())
            .putFloat("activeDistance", distance.toFloat())
            .putFloat("activeTop", top.toFloat())
            .putFloat("total", prefs.getFloat("total", 0f))
            .putFloat("tripA", prefs.getFloat("tripA", 0f))
            .putFloat("tripB", prefs.getFloat("tripB", 0f))
            .apply()
    }

    private fun buildNotification(isPaused: Boolean): Notification {
        val pending = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val title = if (isPaused) "MOTO ODO • Dijeda sementara" else "MOTO ODO • Tracking aktif"
        val subtitle = if (isPaused) {
            "Buka aplikasi untuk melanjutkan perjalanan"
        } else {
            "Buka aplikasi untuk menghentikan perjalanan"
        }
        return NotificationCompat.Builder(this, "tracking")
            .setSmallIcon(R.drawable.odo_tracking_gps)
            .setContentTitle(title)
            .setContentText(subtitle)
            .setContentIntent(pending)
            .setOngoing(true)
            .build()
    }

    override fun onBind(intent: Intent?) = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            "PAUSE" -> {
                if (running && !paused) {
                    paused = true
                    speed = 0.0
                    previous = null
                    prefs.edit().putBoolean("activePaused", true).apply()
                    val manager = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
                    manager.notify(1, buildNotification(true))
                    maybeRefreshWidgets(force = true)
                }
                return START_STICKY
            }
            "RESUME" -> {
                if (running && paused) {
                    paused = false
                    previous = null
                    prefs.edit().putBoolean("activePaused", false).apply()
                    val manager = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
                    manager.notify(1, buildNotification(false))
                    maybeRefreshWidgets(force = true)
                }
                return START_STICKY
            }
            "ABORT" -> {
                aborting = true
                started = 0L
                prefs.edit().remove("activePaused").apply()
                OdoWidgetUpdater.updateAllWidgets(this)
                stopSelf()
                return START_NOT_STICKY
            }
            "STOP" -> {
                if (started > 0L) {
                    val endMs = System.currentTimeMillis()
                    val elapsedSec = max(1.0, (endMs - started) / 1000.0)
                    val history = JSONArray(prefs.getString("history", "[]"))
                    history.put(
                        JSONObject()
                            .put("id", "trip_$started")
                            .put("start", started)
                            .put("end", endMs)
                            .put("distance", distance)
                            .put("top", top)
                            .put("average", distance / elapsedSec * 3.6)
                            .put("route", route)
                    )
                    prefs.edit()
                        .putString("history", history.toString())
                        .remove("activeRoute")
                        .remove("activeStart")
                        .remove("activeDistance")
                        .remove("activeTop")
                        .remove("activePaused")
                        .apply()
                    started = 0L
                }
                aborting = true
                OdoWidgetUpdater.updateAllWidgets(this)
                stopSelf()
                return START_NOT_STICKY
            }
        }

        if (running) return START_STICKY
        if (ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.ACCESS_FINE_LOCATION
            ) != PackageManager.PERMISSION_GRANTED
        ) {
            stopSelf()
            return START_NOT_STICKY
        }

        val manager = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(
                NotificationChannel(
                    "tracking",
                    "Pelacakan perjalanan",
                    NotificationManager.IMPORTANCE_LOW
                )
            )
        }
        startForeground(1, buildNotification(false))

        aborting = false
        paused = false
        isAlive = true
        started = prefs.getLong("activeStart", System.currentTimeMillis())
        route = JSONArray(prefs.getString("activeRoute", "[]"))
        distance = prefs.getFloat("activeDistance", 0f).toDouble()
        lastWidgetDistance = distance
        lastWidgetPushMs = SystemClock.elapsedRealtime()
        top = prefs.getFloat("activeTop", 0f).toDouble()
        previous = null
        running = true
        prefs.edit()
            .putLong("activeStart", started)
            .putBoolean("activePaused", false)
            .apply()
        OdoWidgetUpdater.updateAllWidgets(this)
        handler.post(checkpoint)
        wake = (getSystemService(POWER_SERVICE) as PowerManager)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "MOTOODO:Tracking")
            .apply { acquire(12 * 60 * 60 * 1000L) }

        try {
            fused.requestLocationUpdates(
                LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, 1000)
                    .setMinUpdateIntervalMillis(500)
                    .setMaxUpdateDelayMillis(1000)
                    .build(),
                callback,
                Looper.getMainLooper()
            ).addOnFailureListener { stopSelf() }

            listOf(Sensor.TYPE_ACCELEROMETER, Sensor.TYPE_GYROSCOPE).forEach { type ->
                sensors.getDefaultSensor(type)?.let {
                    sensors.registerListener(this, it, SensorManager.SENSOR_DELAY_GAME)
                }
            }
            handler.post(ticker)
        } catch (_: SecurityException) {
            stopSelf()
        }
        return START_STICKY
    }

    private fun accept(location: Location) {
        // Filter akurasi GPS: abaikan titik dengan accuracy > 25.0 meter atau fix basi (> 5 detik)
        if (!location.hasAccuracy() ||
            location.accuracy > 25.0f ||
            SystemClock.elapsedRealtimeNanos() - location.elapsedRealtimeNanos > 5_000_000_000L
        ) {
            return
        }
        val old = previous
        if (old != null && location.elapsedRealtimeNanos <= old.elapsedRealtimeNanos) return

        val lon = location.longitude
        val lat = location.latitude
        if (!lon.isFinite() || !lat.isFinite() || lon !in -180.0..180.0 || lat !in -90.0..90.0) {
            return
        }

        val dt = if (old == null) 0.0 else (location.elapsedRealtimeNanos - old.elapsedRealtimeNanos) / 1e9
        val meters = old?.distanceTo(location)?.toDouble() ?: 0.0
        val maxSpeedMps = 50.0 // 180 km/h

        // Filter lonjakan posisi tidak wajar (> 180 km/h) agar garis rute tidak melompat keluar jalan
        if (old != null && dt > 0.0 && dt <= 10.0 && (meters / dt) > maxSpeedMps) {
            return
        }

        val raw = if (location.hasSpeed()) {
            location.speed.toDouble()
        } else if (dt > 0.0) {
            meters / dt
        } else {
            0.0
        }
        if (!raw.isFinite() || raw > maxSpeedMps) {
            return
        }

        accuracy = location.accuracy.toDouble()
        lastFix = SystemClock.elapsedRealtime()
        if (location.hasBearing() && raw >= 1.39) {
            // Update GPS heading hanya saat bergerak (>= 5 km/h); saat diam/pelan gunakan kompas
            heading = location.bearing.toDouble()
        }

        val hadFirstPoint = route.length() > 0
        if (!hadFirstPoint) {
            route.put(JSONArray(listOf(lon, lat)))
        }
        prefs.edit()
            .putFloat("lastLon", lon.toFloat())
            .putFloat("lastLat", lat.toFloat())
            .putString("activeRoute", route.toString())
            .apply()
        sink?.success(
            mapOf(
                "lastLon" to lon,
                "lastLat" to lat,
                "heading" to heading,
                "activeRoute" to route.toString()
            )
        )
        if (!hadFirstPoint) {
            maybeRefreshWidgets(force = true)
        }

        if (paused) {
            speed = 0.0
            previous = location
            return
        }

        val moving = raw > 0.8 &&
            (Build.VERSION.SDK_INT < 26 || !location.hasSpeedAccuracy() || location.speedAccuracyMetersPerSecond < 3.0f)
        speed = if (moving && raw <= maxSpeedMps) raw * 3.6 else 0.0
        if (moving && dt in 0.1..5.0 && meters <= maxSpeedMps * dt) {
            val delta = min(meters, raw * dt + location.accuracy)
            distance += delta
            val editor = prefs.edit()
            listOf("total", "tripA", "tripB").forEach {
                editor.putFloat(it, prefs.getFloat(it, 0f) + delta.toFloat())
            }
            // Rekam seluruh titik GPS asli yang akurat agar lekukan tikungan tajam tetap mulus mengikuti aspal jalan
            route.put(JSONArray(listOf(lon, lat)))
            editor.putString("activeRoute", route.toString())
                .putFloat("lastLon", lon.toFloat())
                .putFloat("lastLat", lat.toFloat())
                .putLong("activeStart", started)
                .putBoolean("activePaused", false)
                .putFloat("activeDistance", distance.toFloat())
                .putFloat("activeTop", max(top, speed).toFloat())
                .apply()
            sink?.success(
                mapOf(
                    "activeRoute" to route.toString(),
                    "lastLon" to lon,
                    "lastLat" to lat,
                    "heading" to heading
                )
            )
            maybeRefreshWidgets()
        }
        top = max(top, speed)
        previous = location
        prefs.edit().putString("activeRoute", route.toString()).putLong("activeStart", started).apply()
    }

    override fun onSensorChanged(event: SensorEvent) {
        if (event.sensor.type == Sensor.TYPE_ACCELEROMETER) {
            for (i in 0..2) gravity[i] = gravity[i] * 0.9 + event.values[i] * 0.1
            val measured = Math.toDegrees(atan2(-gravity[0], gravity[1]))
            lean = lean * 0.98 + measured * 0.02
            force = sqrt((0..2).sumOf { (event.values[it] - gravity[it]).pow(2) }) / SensorManager.GRAVITY_EARTH
        } else {
            if (gyroTime != 0L) {
                lean += Math.toDegrees(
                    -event.values[2].toDouble() * ((event.timestamp - gyroTime) / 1e9).coerceIn(0.0, 0.1)
                )
            }
            gyroTime = event.timestamp
        }
        lean = lean.coerceIn(-90.0, 90.0)
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    override fun onDestroy() {
        isAlive = false
        running = false
        paused = false
        handler.removeCallbacks(ticker)
        fused.removeLocationUpdates(callback)
        sensors.unregisterListener(this)
        wake?.let { if (it.isHeld) it.release() }
        handler.removeCallbacks(checkpoint)
        if (!aborting) {
            saveActive()
        }
        OdoWidgetUpdater.updateAllWidgets(this)
        sink?.success(mapOf("running" to false, "paused" to false, "speed" to 0.0))
        super.onDestroy()
    }
}
