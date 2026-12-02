package com.motoodo.app

import android.Manifest
import android.app.*
import android.content.Intent
import android.content.SharedPreferences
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
import java.util.Calendar
import java.util.Locale
import kotlin.math.*

class TelemetryService : Service(), SensorEventListener {
    companion object {
        private const val MIN_WIDGET_REFRESH_MS = 5_000L
        private const val SETTLE_WIDGET_REFRESH_MS = 5_000L
        private const val MIN_WIDGET_MOVE_METERS = 3.0
        private const val MOVING_WAKELOCK_WINDOW_MS = 3L * 60L * 1000L

        @Volatile
        var sink: EventChannel.EventSink? = null

        @Volatile
        var isAlive: Boolean = false

        @Volatile
        private var activeInstance: TelemetryService? = null

        var uiVisible = false
            set(value) {
                field = value
                onFlutterSinkChanged()
            }

        // Called on the main looper, like location delivery and service commands.
        fun finishSession(context: android.content.Context) {
            val service = activeInstance
            if (service != null && service.running) {
                service.saveActive()
                service.aborting = true
                service.running = false
                service.started = 0L
                service.handler.removeCallbacks(service.checkpoint)
            }
            context.stopService(Intent(context, TelemetryService::class.java))
            OdoWidgetUpdater.finalizeOrphanActiveTrip(context.getSharedPreferences("odo", 0))
        }

        fun onFlutterSinkChanged() {
            val svc = activeInstance ?: return
            svc.handler.post { svc.syncPowerProfile() }
        }

        fun localDayKey(epochMs: Long): String {
            val cal = Calendar.getInstance()
            cal.timeInMillis = epochMs
            return String.format(
                Locale.US,
                "%04d-%02d-%02d",
                cal.get(Calendar.YEAR),
                cal.get(Calendar.MONTH) + 1,
                cal.get(Calendar.DAY_OF_MONTH)
            )
        }

        fun persistCompletedSessionToPrefs(
            prefs: SharedPreferences,
            startMs: Long,
            endMs: Long,
            distMeters: Double,
            topKmh: Double,
            routeArr: JSONArray,
            source: String
        ) {
            if (startMs <= 0L) return
            val safeEnd = max(startMs, endMs)
            val elapsedSec = max(1.0, (safeEnd - startMs) / 1000.0)
            val safeDist = distMeters.coerceAtLeast(0.0)
            val safeTop = topKmh.coerceAtLeast(0.0)
            val isMeaningful = safeDist >= 5.0 || routeArr.length() >= 2
            val isAuto = source == "auto_track"

            val sessionObj = JSONObject()
                .put("id", "trip_$startMs")
                .put("start", startMs)
                .put("end", safeEnd)
                .put("distance", safeDist)
                .put("top", safeTop)
                .put("average", safeDist / elapsedSec * 3.6)
                .put("route", routeArr)
                .put("source", source)

            val editor = prefs.edit()
            if (isAuto || isMeaningful) {
                val history = try {
                    JSONArray(prefs.getString("history", "[]") ?: "[]")
                } catch (_: Exception) {
                    JSONArray()
                }
                history.put(sessionObj)
                editor.putString("history", history.toString())
                if (isAuto) editor.putString("lastAutoTrackSession", sessionObj.toString())
            }
            editor.apply()
        }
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
    private var sessionDay = ""
    private var sessionSource = "auto_track"
    private var lastFix = 0L
    private var lastWidgetPushMs = 0L
    private var lastWidgetDistance = 0.0
    private var lastWidgetLocation: Location? = null
    private var wasMovingOnLastFix = false
    private var stateDirty = false
    private var tickerScheduled = false
    private var sensorsRegistered = false
    private var activeLocationForegroundMode: Boolean? = null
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
            tickerScheduled = false
            if (!running || !uiVisible || sink == null) return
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
            tickerScheduled = true
            handler.postDelayed(this, 100)
        }
    }

    private val checkpoint = object : Runnable {
        override fun run() {
            if (!running) return
            if (stateDirty) {
                saveActive()
                stateDirty = false
            }
            handler.postDelayed(this, 10_000L)
        }
    }

    /**
     * Menyesuaikan profil daya berdasarkan apakah layar aplikasi Flutter sedang aktif (sink != null)
     * atau berjalan murni di latar belakang untuk Auto Track & Widget (sink == null):
     * - Di latar belakang: matikan total Accelerometer/Gyroscope 50Hz & ticker 100ms, serta gunakan
     *   interval lokasi adaptif (4 detik / min perpindahan 4m) agar sangat hemat baterai!
     */
    private fun syncPowerProfile() {
        if (!running) return
        val uiAttached = uiVisible && sink != null

        if (uiAttached) {
            if (!sensorsRegistered) {
                listOf(Sensor.TYPE_ACCELEROMETER, Sensor.TYPE_GYROSCOPE).forEach { type ->
                    sensors.getDefaultSensor(type)?.let {
                        sensors.registerListener(this, it, SensorManager.SENSOR_DELAY_GAME)
                    }
                }
                sensorsRegistered = true
            }
            if (!tickerScheduled) {
                tickerScheduled = true
                handler.post(ticker)
            }
        } else {
            if (sensorsRegistered) {
                sensors.unregisterListener(this)
                sensorsRegistered = false
            }
            if (tickerScheduled) {
                handler.removeCallbacks(ticker)
                tickerScheduled = false
            }
        }

        if (activeLocationForegroundMode != uiAttached) {
            if (ContextCompat.checkSelfPermission(
                    this,
                    Manifest.permission.ACCESS_FINE_LOCATION
                ) == PackageManager.PERMISSION_GRANTED
            ) {
                try {
                    fused.removeLocationUpdates(callback)
                    val request = if (uiAttached) {
                        LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, 1000L)
                            .setMinUpdateIntervalMillis(500L)
                            .setMaxUpdateDelayMillis(1000L)
                            .build()
                    } else {
                        LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, 4000L)
                            .setMinUpdateIntervalMillis(2000L)
                            .setMaxUpdateDelayMillis(6000L)
                            .setMinUpdateDistanceMeters(0.0f)
                            .setWaitForAccurateLocation(false)
                            .build()
                    }
                    fused.requestLocationUpdates(request, callback, Looper.getMainLooper())
                        .addOnFailureListener { stopSelf() }
                    activeLocationForegroundMode = uiAttached
                } catch (_: SecurityException) {
                    stopSelf()
                }
            }
        }
    }

    private fun renewMovingWakeLock() {
        try {
            val wl = wake ?: (getSystemService(POWER_SERVICE) as PowerManager)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "MOTOODO:Tracking")
                .also {
                    it.setReferenceCounted(false)
                    wake = it
                }
            wl.acquire(MOVING_WAKELOCK_WINDOW_MS)
        } catch (_: Exception) {
        }
    }

    private fun maybeRefreshWidgets(
        force: Boolean = false,
        currentLocation: Location? = null,
        justStoppedMoving: Boolean = false
    ) {
        val now = SystemClock.elapsedRealtime()
        val elapsedSincePush = now - lastWidgetPushMs
        val distDelta = abs(distance - lastWidgetDistance)
        val posShift = if (currentLocation != null && lastWidgetLocation != null) {
            lastWidgetLocation!!.distanceTo(currentLocation).toDouble()
        } else if (currentLocation != null) {
            Double.POSITIVE_INFINITY
        } else {
            0.0
        }

        val movedEnough = (distDelta >= MIN_WIDGET_MOVE_METERS || posShift >= MIN_WIDGET_MOVE_METERS) &&
            elapsedSincePush >= MIN_WIDGET_REFRESH_MS
        val settledAfterMove = justStoppedMoving &&
            distDelta >= 5.0 &&
            elapsedSincePush >= SETTLE_WIDGET_REFRESH_MS

        if (force || movedEnough || settledAfterMove) {
            lastWidgetDistance = distance
            lastWidgetPushMs = now
            if (currentLocation != null) {
                lastWidgetLocation = Location(currentLocation)
            }
            OdoWidgetUpdater.updateAllWidgets(this)
        }
    }

    private fun saveActive() {
        if (started == 0L || aborting) return
        prefs.edit()
            .putLong("activeStart", started)
            .putString("activeSessionDay", sessionDay)
            .putString("activeSessionSource", sessionSource)
            .putBoolean("activePaused", paused)
            .putString("activeRoute", route.toString())
            .putFloat("activeDistance", distance.toFloat())
            .putFloat("activeTop", top.toFloat())
            .putFloat("lastHeading", heading.toFloat())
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
        val distKm = String.format(Locale.US, "%.2f", distance / 1000.0).replace('.', ',')
        val title = if (isPaused) {
            "MOTO ODO • Auto Track Dijeda"
        } else {
            "MOTO ODO • Auto Track ON ($distKm km)"
        }
        val subtitle = if (isPaused) {
            "Ketuk untuk melanjutkan sesi perjalanan"
        } else {
            "Merekam rute & jarak GPS secara otomatis"
        }
        return NotificationCompat.Builder(this, "tracking")
            .setSmallIcon(R.drawable.odo_tracking_gps)
            .setContentTitle(title)
            .setContentText(subtitle)
            .setContentIntent(pending)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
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
                running = false
                started = 0L
                prefs.edit()
                    .remove("activeStart")
                    .remove("activeSessionDay")
                    .remove("activeSessionSource")
                    .remove("activeRoute")
                    .remove("activeDistance")
                    .remove("activeTop")
                    .remove("activePaused")
                    .apply()
                OdoWidgetUpdater.updateAllWidgets(this)
                stopSelf()
                return START_NOT_STICKY
            }
            "STOP" -> {
                finishSession(this)
                OdoWidgetUpdater.updateAllWidgets(this)
                return START_NOT_STICKY
            }
        }

        if (running) {
            syncPowerProfile()
            return START_STICKY
        }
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

        val nowMs = System.currentTimeMillis()
        val todayKey = localDayKey(nowMs)

        // Jika terdapat sesi lama yang tertinggal dari hari sebelumnya, simpan dulu lalu mulai sesi baru hari ini
        val savedStart = prefs.getLong("activeStart", 0L)
        val savedDay = prefs.getString("activeSessionDay", null) ?: if (savedStart > 0L) localDayKey(savedStart) else todayKey
        if (savedStart > 0L && savedDay != todayKey && prefs.getString("activeSessionSource", "auto_track") == "auto_track") {
            val prevRoute = try {
                JSONArray(prefs.getString("activeRoute", "[]") ?: "[]")
            } catch (_: Exception) {
                JSONArray()
            }
            val prevDist = prefs.getFloat("activeDistance", 0f).toDouble()
            val prevTop = prefs.getFloat("activeTop", 0f).toDouble()
            val prevSrc = prefs.getString("activeSessionSource", "auto_track") ?: "auto_track"
            persistCompletedSessionToPrefs(
                prefs = prefs,
                startMs = savedStart,
                endMs = nowMs,
                distMeters = prevDist,
                topKmh = prevTop,
                routeArr = prevRoute,
                source = prevSrc
            )
            prefs.edit()
                .putLong("activeStart", nowMs)
                .putString("activeSessionDay", todayKey)
                .putString("activeRoute", "[]")
                .putFloat("activeDistance", 0f)
                .putFloat("activeTop", 0f)
                .apply()
        }

        aborting = false
        paused = prefs.getBoolean("activePaused", false)
        isAlive = true
        activeInstance = this
        started = prefs.getLong("activeStart", nowMs).let { if (it > 0L) it else nowMs }
        sessionDay = prefs.getString("activeSessionDay", null) ?: localDayKey(started)
        sessionSource = prefs.getString("activeSessionSource", null)
            ?: if (prefs.getBoolean("autoTracking", true)) "auto_track" else "gps"
        route = try {
            JSONArray(prefs.getString("activeRoute", "[]") ?: "[]")
        } catch (_: Exception) {
            JSONArray()
        }
        distance = prefs.getFloat("activeDistance", 0f).toDouble().coerceAtLeast(0.0)
        heading = prefs.getFloat("lastHeading", 0f).toDouble()
        lastWidgetDistance = distance
        lastWidgetPushMs = SystemClock.elapsedRealtime()
        lastWidgetLocation = null
        wasMovingOnLastFix = false
        top = prefs.getFloat("activeTop", 0f).toDouble().coerceAtLeast(0.0)
        previous = null
        activeLocationForegroundMode = null
        running = true

        startForeground(1, buildNotification(paused))
        renewMovingWakeLock()

        prefs.edit()
            .putLong("activeStart", started)
            .putString("activeSessionDay", sessionDay)
            .putString("activeSessionSource", sessionSource)
            .putBoolean("activePaused", paused)
            .apply()
        OdoWidgetUpdater.updateAllWidgets(this)
        sink?.success(mapOf("running" to true, "paused" to paused, "activeDistance" to distance,
            "activeRoute" to route.toString()))
        handler.postDelayed(checkpoint, 10_000L)
        syncPowerProfile()
        // Request an initial fix even while stationary. Route recording still uses accuracy filters.
        try {
            fused.getCurrentLocation(
                CurrentLocationRequest.Builder()
                    .setPriority(Priority.PRIORITY_HIGH_ACCURACY)
                    .setMaxUpdateAgeMillis(0L)
                    .setDurationMillis(20_000L)
                    .build(), null
            ).addOnSuccessListener { location ->
                if (location != null && running && !aborting) accept(location)
            }
        } catch (_: SecurityException) {
            sink?.success(mapOf("gpsAvailable" to false))
        }
        return START_STICKY
    }

    private fun accept(location: Location) {
        // Background fixes may arrive as a batch. Never reuse a fix from before this session.
        if (!running || aborting || location.time < started || !location.hasAccuracy() ||
            location.accuracy > 25.0f ||
            SystemClock.elapsedRealtimeNanos() - location.elapsedRealtimeNanos > 30_000_000_000L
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

        // Rollover otomatis pergantian hari lokal saat Auto Track tetap ON melewati tengah malam
        val nowMs = location.time
        val todayKey = localDayKey(nowMs)
        if (sessionSource == "auto_track" && todayKey != sessionDay) {
            persistCompletedSessionToPrefs(
                prefs = prefs,
                startMs = started,
                endMs = nowMs,
                distMeters = distance,
                topKmh = top,
                routeArr = route,
                source = sessionSource
            )
            started = nowMs
            sessionDay = todayKey
            distance = 0.0
            top = 0.0
            route = JSONArray().apply { put(JSONArray(listOf(lon, lat))) }
            previous = location
            lastWidgetDistance = 0.0
            prefs.edit().putLong("widgetFixTime", location.time)
                .putFloat("lastLon", lon.toFloat()).putFloat("lastLat", lat.toFloat()).apply()
            saveActive()
            if (uiVisible) sink?.success(
                mapOf(
                    "activeDistance" to 0.0,
                    "activeRoute" to route.toString(),
                    "lastLon" to lon,
                    "lastLat" to lat,
                    "heading" to heading
                )
            )
            maybeRefreshWidgets(force = true, currentLocation = location)
            return
        }

        val dt = if (old == null) 0.0 else (location.elapsedRealtimeNanos - old.elapsedRealtimeNanos) / 1e9
        val meters = old?.distanceTo(location)?.toDouble() ?: 0.0
        val maxSpeedMps = 50.0 // 180 km/h

        // Filter lonjakan posisi tidak wajar (> 180 km/h) agar garis rute tidak melompat keluar jalan
        if (old != null && dt > 0.0 && dt <= 30.0 && (meters / dt) > maxSpeedMps) {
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
            heading = ((location.bearing.toDouble() % 360.0) + 360.0) % 360.0
        } else if (old != null && meters >= 4.0) {
            heading = ((old.bearingTo(location).toDouble() % 360.0) + 360.0) % 360.0
        }

        val hadFirstPoint = route.length() > 0
        if (!hadFirstPoint) {
            route.put(JSONArray(listOf(lon, lat, speed, location.time)))
            prefs.edit()
                .putLong("widgetFixTime", location.time)
                .putFloat("lastLon", lon.toFloat())
                .putFloat("lastLat", lat.toFloat())
                .putFloat("lastHeading", heading.toFloat())
                .putString("activeRoute", route.toString())
                .apply()
        } else {
            // Hindari menulis ulang string JSON besar saat diam; cukup update koordinat bila bergeser >= 3m
            val shiftedFromLastWidget = lastWidgetLocation?.distanceTo(location) ?: Float.MAX_VALUE
            if (shiftedFromLastWidget >= 3.0f) {
                prefs.edit()
                    .putLong("widgetFixTime", location.time)
                .putFloat("lastLon", lon.toFloat())
                    .putFloat("lastLat", lat.toFloat())
                    .putFloat("lastHeading", heading.toFloat())
                    .apply()
            }
        }

        if (uiVisible) sink?.success(
            mapOf(
                "lastLon" to lon,
                "lastLat" to lat,
                "heading" to heading,
                "activeRoute" to route.toString()
            )
        )
        if (!hadFirstPoint) {
            maybeRefreshWidgets(force = true, currentLocation = location)
        }

        if (paused) {
            speed = 0.0
            previous = location
            return
        }

        // Dukung interval background 4 detik (dt bisa mencapai ~6–8 detik saat sinyal agak tertunda)
        val moving = (if (location.hasSpeed()) raw >= 1.0 else
            dt in 0.5..30.0 && meters >= max(4.5, location.accuracy.toDouble()) && meters / dt >= 1.0) &&
            (Build.VERSION.SDK_INT < 26 || !location.hasSpeedAccuracy() || location.speedAccuracyMetersPerSecond < 3.5f)
        speed = if (moving && raw <= maxSpeedMps) max(raw, if (dt > 0.0) meters / dt else 0.0) * 3.6 else 0.0

        if (moving && dt in 0.1..30.0 && meters >= 1.5 && meters <= maxSpeedMps * dt) {
            renewMovingWakeLock()
            val maxReasonableMeters = max(raw, meters / dt) * dt + location.accuracy
            val delta = min(meters, maxReasonableMeters)
            distance += delta
            top = max(top, speed)

            val editor = prefs.edit()
            listOf("total", "tripA", "tripB").forEach {
                editor.putFloat(it, prefs.getFloat(it, 0f) + delta.toFloat())
            }
            route.put(JSONArray(listOf(lon, lat, speed, location.time)))
            editor.putString("activeRoute", route.toString())
                .putLong("widgetFixTime", location.time)
                .putFloat("lastLon", lon.toFloat())
                .putFloat("lastLat", lat.toFloat())
                .putFloat("lastHeading", heading.toFloat())
                .putLong("activeStart", started)
                .putString("activeSessionDay", sessionDay)
                .putString("activeSessionSource", sessionSource)
                .putBoolean("activePaused", false)
                .putFloat("activeDistance", distance.toFloat())
                .putFloat("activeTop", top.toFloat())
                .apply()
            stateDirty = false

            if (uiVisible) sink?.success(
                mapOf(
                    "activeDistance" to distance,
                    "activeRoute" to route.toString(),
                    "lastLon" to lon,
                    "lastLat" to lat,
                    "heading" to heading
                )
            )
            maybeRefreshWidgets(currentLocation = location)
            wasMovingOnLastFix = true
        } else if (wasMovingOnLastFix) {
            // Motor baru saja berhenti setelah bergerak: lakukan satu refresh "settle" agar titik terakhir muncul di widget
            wasMovingOnLastFix = false
            val manager = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
            manager.notify(1, buildNotification(false))
            maybeRefreshWidgets(currentLocation = location, justStoppedMoving = true)
        }

        previous = location
    }

    override fun onSensorChanged(event: SensorEvent) {
        if (!uiVisible || sink == null) return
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
        if (activeInstance === this) {
            activeInstance = null
        }
        running = false
        paused = false
        if (tickerScheduled) {
            handler.removeCallbacks(ticker)
            tickerScheduled = false
        }
        fused.removeLocationUpdates(callback)
        if (sensorsRegistered) {
            sensors.unregisterListener(this)
            sensorsRegistered = false
        }
        wake?.let {
            try {
                if (it.isHeld) it.release()
            } catch (_: Exception) {
            }
        }
        handler.removeCallbacks(checkpoint)
        if (!aborting) {
            saveActive()
        }
        OdoWidgetUpdater.updateAllWidgets(this)
        sink?.success(mapOf("running" to false, "paused" to false, "speed" to 0.0))
        super.onDestroy()
    }
}
