package com.motoodo.app

import android.Manifest
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.location.LocationManager
import android.net.Uri
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import androidx.core.content.ContextCompat
import com.google.android.gms.location.LocationServices
import com.google.android.gms.tasks.Tasks
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.roundToLong

enum class WidgetMaintUrgency {
    SAFE,
    DUE_SOON,
    OVERDUE,
    DISABLED
}

data class WidgetMaintEntry(
    val id: String,
    val name: String,
    val urgency: WidgetMaintUrgency
)

/**
 * Representasi sesi Auto Track untuk Home Screen Widget:
 * - isSessionActive == true (Auto Track ON): jarak & rute sesi aktif hari ini (mulai dari 0,00 km).
 * - isSessionActive == false (Auto Track OFF): jarak & rute dari sesi Auto Track terakhir yang selesai.
 */
data class WidgetAutoTrackSelection(
    val isSessionActive: Boolean,
    val hasCompletedSession: Boolean,
    val sessionId: String?,
    val sessionDistanceMeters: Double,
    val sessionRoute: List<Pair<Double, Double>>
)

data class WidgetStateSnapshot(
    val totalMeters: Double,
    val tripAMeters: Double,
    val useMiles: Boolean,
    val highContrast: Boolean,
    val autoTracking: Boolean,
    val isRunning: Boolean,
    val isPaused: Boolean,
    val gpsAvailable: Boolean,
    val bikeName: String,
    val maintenance: Map<String, WidgetMaintEntry>,
    val sessionSelection: WidgetAutoTrackSelection,
    val lastLon: Double?,
    val lastLat: Double?,
    val lastHeadingDeg: Double,
    val mapZoomBias: Int
)

object OdoWidgetUpdater {
    const val PREFS_NAME = "odo"
    const val ACTION_TOGGLE_TRACKING = "com.motoodo.app.ACTION_WIDGET_TOGGLE_TRACKING"
    const val ACTION_TOGGLE_AUTO_TRACKING = "com.motoodo.app.ACTION_WIDGET_TOGGLE_AUTO_TRACKING"
    const val ACTION_REFRESH = "com.motoodo.app.ACTION_WIDGET_REFRESH"
    const val ACTION_MAP_ZOOM_IN = "com.motoodo.app.ACTION_WIDGET_MAP_ZOOM_IN"
    const val ACTION_MAP_ZOOM_OUT = "com.motoodo.app.ACTION_WIDGET_MAP_ZOOM_OUT"
    const val ACTION_MAP_LOCATE = "com.motoodo.app.ACTION_WIDGET_MAP_LOCATE"
    const val EXTRA_NAV_TARGET = "odo_nav_target"
    const val NAV_DASHBOARD = "dashboard"
    const val NAV_HISTORY = "history"
    const val NAV_LATEST_TRIP = "latest_trip"
    const val NAV_MAINTENANCE = "maintenance"
    const val NAV_START_TRACKING = "start_tracking"

    private val widgetExecutor = Executors.newFixedThreadPool(2)

    @Volatile
    private var watchingGps = false

    // Palet Peta Jalan Vektor Asli OpenFreeMap (Dark Slate)
    private val COLOR_ACTIVE = 0xFF49CDA5.toInt()
    private val COLOR_MAP_BG = 0xFF181C26.toInt()
    private val COLOR_MAP_PARK = 0xFF1B2828.toInt()
    private val COLOR_MAP_WATER = 0xFF111927.toInt()
    private val COLOR_MAP_BUILDING_FILL = 0xFF202636.toInt()
    private val COLOR_MAP_BUILDING_EDGE = 0xFF2B3347.toInt()
    private val COLOR_ROAD_MINOR_CASING = 0xFF343C52.toInt()
    private val COLOR_ROAD_MINOR_FILL = 0xFF262C3D.toInt()
    private val COLOR_ROAD_MAJOR_CASING = 0xFF3F4963.toInt()
    private val COLOR_ROAD_MAJOR_FILL = 0xFF2F364B.toInt()
    private val COLOR_ROAD_HWY_CASING = 0xFF4B5778.toInt()
    private val COLOR_ROAD_HWY_FILL = 0xFF37415C.toInt()

    // Garis Rute GPS Sesi Auto Track
    private val COLOR_PINK_OUTER = 0x59FF2A9D
    private val COLOR_PINK_CORE = 0xFFFF5CB8.toInt()
    private val COLOR_LIVE_RED = 0xFFEF4444.toInt()
    private val COLOR_START_DARK = 0xFF111318.toInt()
    private val COLOR_TEXT = 0xFFF1F5F4.toInt()
    private val COLOR_SECONDARY = 0xFFB2C2BE.toInt()
    private val COLOR_MUTED = 0xFF708781.toInt()
    private val COLOR_WARNING = 0xFFE6A23C.toInt()
    private val COLOR_DANGER = 0xFFEF5350.toInt()
    private const val COLOR_BORDER = 0x1AF1F5F4
    private const val COLOR_BORDER_HC = 0x3DF1F5F4

    private val defaultMaintenanceSpecs = listOf(
        Triple("oil", "Oli Mesin", 2500.0),
        Triple("brake", "Kampas Rem", 6000.0),
        Triple("wheel", "Ban Motor", 12000.0),
        Triple("service", "Servis Berkala", 4000.0)
    )

    fun observeGps(context: Context) {
        if (watchingGps) return
        synchronized(this) {
            if (watchingGps) return
            val app = context.applicationContext
            val receiver = object : BroadcastReceiver() {
                override fun onReceive(ctx: Context, intent: Intent) {
                    val available = gpsAvailable(app)
                    TelemetryService.sink?.success(mapOf("gpsAvailable" to available))
                    val prefs = app.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    if (available && prefs.getBoolean("autoTracking", true) && !TelemetryService.isAlive) {
                        if (!prefs.contains("activeStart")) {
                            val nowMs = System.currentTimeMillis()
                            prefs.edit()
                                .putLong("activeStart", nowMs)
                                .putString("activeSessionDay", TelemetryService.localDayKey(nowMs))
                                .putString("activeSessionSource", "auto_track")
                                .putString("activeRoute", "[]")
                                .putFloat("activeDistance", 0f)
                                .putFloat("activeTop", 0f)
                                .putBoolean("activePaused", false)
                                .apply()
                        }
                        try {
                            ContextCompat.startForegroundService(
                                app,
                                Intent(app, TelemetryService::class.java)
                            )
                        } catch (_: Exception) {
                        }
                    }
                    updateAllWidgets(app, forceLocationQuery = available)
                }
            }
            ContextCompat.registerReceiver(
                app,
                receiver,
                IntentFilter(LocationManager.PROVIDERS_CHANGED_ACTION),
                ContextCompat.RECEIVER_NOT_EXPORTED
            )
            watchingGps = true
        }
    }

    fun gpsAvailable(context: Context): Boolean {
        val manager = context.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        return ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.ACCESS_FINE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED &&
            manager.isProviderEnabled(LocationManager.GPS_PROVIDER)
    }

    private fun resolveAllLargeWidgetIds(
        context: Context,
        manager: AppWidgetManager
    ): IntArray {
        val ids = LinkedHashSet<Int>()
        val motoComp = ComponentName(context, MotoOdoWidgetProvider::class.java)
        manager.getAppWidgetIds(motoComp)?.forEach { ids.add(it) }
        val legacyComp = ComponentName(context, OdoWidgetLargeProvider::class.java)
        manager.getAppWidgetIds(legacyComp)?.forEach { ids.add(it) }
        return ids.toIntArray()
    }

    fun updateAllWidgets(
        context: Context,
        pendingResult: BroadcastReceiver.PendingResult? = null,
        forceLocationQuery: Boolean = false
    ) {
        val appContext = context.applicationContext
        observeGps(appContext)
        widgetExecutor.execute {
            try {
                val manager = AppWidgetManager.getInstance(appContext)
                val smallComponent = ComponentName(appContext, OdoWidgetSmallProvider::class.java)
                val smallIds = manager.getAppWidgetIds(smallComponent) ?: IntArray(0)
                val largeIds = resolveAllLargeWidgetIds(appContext, manager)

                if (smallIds.isEmpty() && largeIds.isEmpty()) {
                    return@execute
                }

                maybeRefreshLastKnownLocationSync(appContext, forceQuery = forceLocationQuery)
                val snapshot = readSnapshot(appContext)

                if (smallIds.isNotEmpty()) {
                    for (widgetId in smallIds) {
                        manager.updateAppWidget(widgetId, buildSmallRemoteViews(appContext, snapshot))
                    }
                }

                if (largeIds.isNotEmpty()) {
                    for (widgetId in largeIds) {
                        val options = manager.getAppWidgetOptions(widgetId)
                        val views = buildLargeRemoteViews(
                            context = appContext,
                            snapshot = snapshot,
                            options = options,
                            allowNetworkTiles = true
                        )
                        manager.updateAppWidget(widgetId, views)
                    }
                }
            } catch (_: Exception) {
            } finally {
                try {
                    pendingResult?.finish()
                } catch (_: Exception) {
                }
            }
        }
    }

    fun updateSmallWidgets(
        context: Context,
        manager: AppWidgetManager,
        appWidgetIds: IntArray,
        pendingResult: BroadcastReceiver.PendingResult? = null
    ) {
        val appContext = context.applicationContext
        observeGps(appContext)
        widgetExecutor.execute {
            try {
                val snapshot = readSnapshot(appContext)
                for (widgetId in appWidgetIds) {
                    manager.updateAppWidget(widgetId, buildSmallRemoteViews(appContext, snapshot))
                }
            } catch (_: Exception) {
            } finally {
                try {
                    pendingResult?.finish()
                } catch (_: Exception) {
                }
            }
        }
    }

    fun updateLargeWidgets(
        context: Context,
        manager: AppWidgetManager,
        appWidgetIds: IntArray,
        pendingResult: BroadcastReceiver.PendingResult? = null
    ) {
        val appContext = context.applicationContext
        observeGps(appContext)
        widgetExecutor.execute {
            try {
                // Render awal cepat menggunakan tile dari cache lokal
                val quickSnap = readSnapshot(appContext)
                for (widgetId in appWidgetIds) {
                    val options = manager.getAppWidgetOptions(widgetId)
                    manager.updateAppWidget(
                        widgetId,
                        buildLargeRemoteViews(appContext, quickSnap, options, allowNetworkTiles = false)
                    )
                }

                maybeRefreshLastKnownLocationSync(appContext, forceQuery = false)
                val fullSnap = readSnapshot(appContext)
                for (widgetId in appWidgetIds) {
                    val options = manager.getAppWidgetOptions(widgetId)
                    manager.updateAppWidget(
                        widgetId,
                        buildLargeRemoteViews(appContext, fullSnap, options, allowNetworkTiles = true)
                    )
                }
            } catch (_: Exception) {
            } finally {
                try {
                    pendingResult?.finish()
                } catch (_: Exception) {
                }
            }
        }
    }

    fun handleMapZoomDelta(
        context: Context,
        delta: Int,
        pendingResult: BroadcastReceiver.PendingResult? = null
    ) {
        val appContext = context.applicationContext
        val prefs = appContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val currentBias = prefs.getInt("widgetMapZoomBias", 0)
        val nextBias = (currentBias + delta).coerceIn(-4, 4)
        prefs.edit().putInt("widgetMapZoomBias", nextBias).apply()
        updateAllWidgets(appContext, pendingResult, forceLocationQuery = false)
    }

    fun handleMapLocateReset(
        context: Context,
        pendingResult: BroadcastReceiver.PendingResult? = null
    ) {
        val appContext = context.applicationContext
        val prefs = appContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().putInt("widgetMapZoomBias", 0).apply()
        updateAllWidgets(appContext, pendingResult, forceLocationQuery = true)
    }

    private fun maybeRefreshLastKnownLocationSync(
        context: Context,
        forceQuery: Boolean
    ) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val hasCoords = prefs.contains("lastLon") && prefs.contains("lastLat")
        val hasPerm = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.ACCESS_FINE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED ||
            ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.ACCESS_COARSE_LOCATION
            ) == PackageManager.PERMISSION_GRANTED

        if (!hasPerm || (hasCoords && !forceQuery)) return

        try {
            val loc = Tasks.await(
                LocationServices.getFusedLocationProviderClient(context).lastLocation,
                2000L,
                TimeUnit.MILLISECONDS
            )
            if (loc != null && loc.longitude.isFinite() && loc.latitude.isFinite()) {
                val editor = prefs.edit()
                    .putFloat("lastLon", loc.longitude.toFloat())
                    .putFloat("lastLat", loc.latitude.toFloat())
                if (loc.hasBearing()) {
                    editor.putFloat("lastHeading", loc.bearing)
                }
                editor.apply()
            }
        } catch (_: Exception) {
        }
    }

    /**
     * Toggle Auto Track dari Home Screen Widget:
     * - Saat dinyalakan (OFF -> ON): mulai sesi baru hari ini (jarak & rute terpisah mulai 0,00 km),
     *   dan nyalakan TelemetryService bila izin lokasi tersedia.
     * - Saat dimatikan (ON -> OFF): hentikan TelemetryService, simpan sesi ke riwayat + lastAutoTrackSession,
     *   lalu tampilkan jarak & rute dari sesi Auto Track terakhir tersebut.
     */
    fun handleToggleAutoTracking(
        context: Context,
        pendingResult: BroadcastReceiver.PendingResult? = null
    ) {
        val appContext = context.applicationContext
        val prefs = appContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val currentAuto = prefs.getBoolean("autoTracking", true)
        val nextAuto = !currentAuto
        prefs.edit()
            .putBoolean("autoTracking", nextAuto)
            .putBoolean("widgetChangedAutoTracking", true)
            .apply()

        if (nextAuto) {
            startNewAutoTrackSession(appContext, prefs, pendingResult)
        } else {
            stopAndSaveAutoTrackSession(appContext, prefs, pendingResult)
        }
    }

    fun handleToggleTracking(
        context: Context,
        pendingResult: BroadcastReceiver.PendingResult? = null
    ) {
        handleToggleAutoTracking(context, pendingResult)
    }

    private fun startNewAutoTrackSession(
        appContext: Context,
        prefs: SharedPreferences,
        pendingResult: BroadcastReceiver.PendingResult?
    ) {
        val hasPerm = ContextCompat.checkSelfPermission(
            appContext,
            Manifest.permission.ACCESS_FINE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED

        if (!hasPerm) {
            TelemetryService.sink?.success(mapOf("autoTracking" to true))
            updateAllWidgets(appContext, pendingResult, forceLocationQuery = false)
            launchActivityTarget(appContext, NAV_START_TRACKING)
            return
        }

        val nowMs = System.currentTimeMillis()
        val todayKey = TelemetryService.localDayKey(nowMs)
        prefs.edit()
            .putLong("activeStart", nowMs)
            .putString("activeSessionDay", todayKey)
            .putString("activeSessionSource", "auto_track")
            .putString("activeRoute", "[]")
            .putFloat("activeDistance", 0f)
            .putFloat("activeTop", 0f)
            .putBoolean("activePaused", false)
            .putInt("widgetMapZoomBias", 0)
            .apply()

        try {
            ContextCompat.startForegroundService(
                appContext,
                Intent(appContext, TelemetryService::class.java)
            )
            TelemetryService.sink?.success(
                mapOf(
                    "autoTracking" to true,
                    "running" to true,
                    "paused" to false,
                    "activeDistance" to 0.0,
                    "activeRoute" to "[]"
                )
            )
        } catch (_: Exception) {
            prefs.edit()
                .remove("activeStart")
                .remove("activeSessionDay")
                .remove("activeSessionSource")
                .apply()
            TelemetryService.sink?.success(mapOf("autoTracking" to true))
            updateAllWidgets(appContext, pendingResult, forceLocationQuery = false)
            launchActivityTarget(appContext, NAV_START_TRACKING)
            return
        }

        updateAllWidgets(appContext, pendingResult, forceLocationQuery = true)
    }

    private fun stopAndSaveAutoTrackSession(
        appContext: Context,
        prefs: SharedPreferences,
        pendingResult: BroadcastReceiver.PendingResult?
    ) {
        var sentToAliveService = false
        if (TelemetryService.isAlive) {
            try {
                appContext.startService(
                    Intent(appContext, TelemetryService::class.java).setAction("STOP")
                )
                sentToAliveService = true
            } catch (_: Exception) {
                sentToAliveService = false
            }
        }

        widgetExecutor.execute {
            if (sentToAliveService) {
                try {
                    Thread.sleep(140L)
                } catch (_: InterruptedException) {
                }
            }
            if (prefs.contains("activeStart")) {
                finalizeOrphanActiveTrip(prefs)
            }
            prefs.edit().putInt("widgetMapZoomBias", 0).apply()
            TelemetryService.sink?.success(
                mapOf(
                    "autoTracking" to false,
                    "running" to false,
                    "paused" to false,
                    "speed" to 0.0
                )
            )
            updateAllWidgets(appContext, pendingResult, forceLocationQuery = false)
        }
    }

    fun finalizeOrphanActiveTrip(prefs: SharedPreferences) {
        val started = prefs.getLong("activeStart", 0L)
        if (started > 0L) {
            val endMs = max(started, System.currentTimeMillis())
            val dist = prefs.getFloat("activeDistance", 0f).toDouble().coerceAtLeast(0.0)
            val top = prefs.getFloat("activeTop", 0f).toDouble().coerceAtLeast(0.0)
            val source = prefs.getString("activeSessionSource", "auto_track") ?: "auto_track"
            val routeArr = try {
                JSONArray(prefs.getString("activeRoute", "[]") ?: "[]")
            } catch (_: Exception) {
                JSONArray()
            }
            TelemetryService.persistCompletedSessionToPrefs(
                prefs = prefs,
                startMs = started,
                endMs = endMs,
                distMeters = dist,
                topKmh = top,
                routeArr = routeArr,
                source = source
            )
            prefs.edit()
                .remove("activeStart")
                .remove("activeSessionDay")
                .remove("activeSessionSource")
                .remove("activeRoute")
                .remove("activeDistance")
                .remove("activeTop")
                .remove("activePaused")
                .apply()
        }
    }

    private fun launchActivityTarget(context: Context, navTarget: String) {
        val launchIntent = Intent(context, MainActivity::class.java).apply {
            action = Intent.ACTION_VIEW
            data = Uri.parse("motoodo://widget/$navTarget")
            putExtra(EXTRA_NAV_TARGET, navTarget)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        context.startActivity(launchIntent)
    }

    fun readSnapshot(context: Context): WidgetStateSnapshot {
        observeGps(context)
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val totalMeters = prefs.getFloat("total", 0f).toDouble().coerceAtLeast(0.0)
        val tripAMeters = prefs.getFloat("tripA", 0f).toDouble().coerceAtLeast(0.0)
        val useMiles = prefs.getBoolean("useMiles", false)
        val highContrast = prefs.getBoolean("highContrast", false)
        val autoTracking = prefs.getBoolean("autoTracking", true)
        val isRunning = prefs.contains("activeStart")
        val isPaused = isRunning && prefs.getBoolean("activePaused", false)
        val gpsReady = gpsAvailable(context)
        val bikeName = prefs.getString("bikeName", null)
            ?.trim()
            ?.takeIf { it.isNotEmpty() }
            ?: "MOTO ODO"

        val odoKm = totalMeters / 1000.0
        val maintMap = parseMaintenance(prefs.getString("widgetMaintenance", null), odoKm)
        val sessionSelection = resolveAutoTrackSession(prefs, autoTracking, isRunning)

        val fallbackRoutePt = sessionSelection.sessionRoute.lastOrNull()
        val lastLon: Double? = if (prefs.contains("lastLon")) {
            prefs.getFloat("lastLon", 106.82715f).toDouble().takeIf { it.isFinite() }
        } else {
            fallbackRoutePt?.first
        }
        val lastLat: Double? = if (prefs.contains("lastLat")) {
            prefs.getFloat("lastLat", -6.17539f).toDouble().takeIf { it.isFinite() }
        } else {
            fallbackRoutePt?.second
        }
        val lastHeadingDeg = prefs.getFloat("lastHeading", 0f).toDouble().let {
            if (it.isFinite()) ((it % 360.0) + 360.0) % 360.0 else 0.0
        }
        val mapZoomBias = prefs.getInt("widgetMapZoomBias", 0).coerceIn(-4, 4)

        return WidgetStateSnapshot(
            totalMeters = totalMeters,
            tripAMeters = tripAMeters,
            useMiles = useMiles,
            highContrast = highContrast,
            autoTracking = autoTracking,
            isRunning = isRunning,
            isPaused = isPaused,
            gpsAvailable = gpsReady,
            bikeName = bikeName,
            maintenance = maintMap,
            sessionSelection = sessionSelection,
            lastLon = lastLon,
            lastLat = lastLat,
            lastHeadingDeg = lastHeadingDeg,
            mapZoomBias = mapZoomBias
        )
    }

    /**
     * Memilih metrik jarak & rute sesi Auto Track:
     * - Saat Auto Track ON (autoTracking == true): menampilkan jarak terkumpul & rute di sesi aktif hari ini
     *   (mulai dari 0,00 km di posisi GPS motor saat ini, memanjang seiring motor bergerak).
     * - Saat Auto Track OFF (autoTracking == false): menampilkan jarak & rute dari sesi Auto Track terakhir
     *   yang sudah selesai (lastAutoTrackSession / fallback riwayat GPS terakhir).
     */
    private fun resolveAutoTrackSession(
        prefs: SharedPreferences,
        autoTracking: Boolean,
        isRunning: Boolean
    ): WidgetAutoTrackSelection {
        if (autoTracking) {
            if (isRunning) {
                val todayKey = TelemetryService.localDayKey(System.currentTimeMillis())
                val savedStart = prefs.getLong("activeStart", 0L)
                val savedDay = prefs.getString("activeSessionDay", null)
                    ?: if (savedStart > 0L) TelemetryService.localDayKey(savedStart) else todayKey

                if (savedDay == todayKey) {
                    val activePts = parseRouteCoordinates(prefs.getString("activeRoute", null))
                    val activeDist = prefs.getFloat("activeDistance", 0f).toDouble().coerceAtLeast(0.0)
                    return WidgetAutoTrackSelection(
                        isSessionActive = true,
                        hasCompletedSession = true,
                        sessionId = "trip_$savedStart",
                        sessionDistanceMeters = activeDist,
                        sessionRoute = activePts
                    )
                }
            }
            return WidgetAutoTrackSelection(
                isSessionActive = true,
                hasCompletedSession = false,
                sessionId = null,
                sessionDistanceMeters = 0.0,
                sessionRoute = emptyList()
            )
        }

        // Auto Track OFF: tampilkan jarak & rute dari sesi Auto Track terakhir yang sudah selesai
        val rawLastAuto = prefs.getString("lastAutoTrackSession", null)
        if (!rawLastAuto.isNullOrBlank()) {
            try {
                val obj = JSONObject(rawLastAuto)
                val dist = obj.optDouble("distance", 0.0).coerceAtLeast(0.0)
                val pts = obj.optJSONArray("route")?.let { parseRouteArray(it) } ?: emptyList()
                val id = obj.optString("id", "").takeIf { it.isNotEmpty() }
                if (pts.isNotEmpty() || dist > 0.0) {
                    return WidgetAutoTrackSelection(
                        isSessionActive = false,
                        hasCompletedSession = true,
                        sessionId = id,
                        sessionDistanceMeters = dist,
                        sessionRoute = pts
                    )
                }
            } catch (_: Exception) {
            }
        }

        val rawHistory = prefs.getString("history", null)
        if (!rawHistory.isNullOrBlank()) {
            try {
                val arr = JSONArray(rawHistory)
                var latestAutoPts: List<Pair<Double, Double>>? = null
                var latestAutoDist = 0.0
                var latestAutoId: String? = null

                var latestMeaningfulGpsPts: List<Pair<Double, Double>>? = null
                var latestMeaningfulGpsDist = 0.0
                var latestMeaningfulGpsId: String? = null

                var anyGpsPts: List<Pair<Double, Double>>? = null
                var anyGpsDist = 0.0
                var anyGpsId: String? = null

                for (i in 0 until arr.length()) {
                    val tripObj = arr.optJSONObject(i) ?: continue
                    val dist = tripObj.optDouble("distance", 0.0).coerceAtLeast(0.0)
                    val src = tripObj.optString("source", "")
                    val id = tripObj.optString("id", "").takeIf { it.isNotEmpty() }
                    val routeArr = tripObj.optJSONArray("route") ?: continue
                    val pts = parseRouteArray(routeArr)
                    if (pts.size >= 2) {
                        anyGpsPts = pts
                        anyGpsDist = dist
                        anyGpsId = id
                        if (src == "auto_track") {
                            latestAutoPts = pts
                            latestAutoDist = dist
                            latestAutoId = id
                        }
                        if (dist >= 50.0) {
                            latestMeaningfulGpsPts = pts
                            latestMeaningfulGpsDist = dist
                            latestMeaningfulGpsId = id
                        }
                    }
                }

                when {
                    latestAutoPts != null -> return WidgetAutoTrackSelection(
                        isSessionActive = false,
                        hasCompletedSession = true,
                        sessionId = latestAutoId,
                        sessionDistanceMeters = latestAutoDist,
                        sessionRoute = latestAutoPts
                    )
                    latestMeaningfulGpsPts != null -> return WidgetAutoTrackSelection(
                        isSessionActive = false,
                        hasCompletedSession = true,
                        sessionId = latestMeaningfulGpsId,
                        sessionDistanceMeters = latestMeaningfulGpsDist,
                        sessionRoute = latestMeaningfulGpsPts
                    )
                    anyGpsPts != null -> return WidgetAutoTrackSelection(
                        isSessionActive = false,
                        hasCompletedSession = true,
                        sessionId = anyGpsId,
                        sessionDistanceMeters = anyGpsDist,
                        sessionRoute = anyGpsPts
                    )
                }
            } catch (_: Exception) {
            }
        }

        return WidgetAutoTrackSelection(
            isSessionActive = false,
            hasCompletedSession = false,
            sessionId = null,
            sessionDistanceMeters = 0.0,
            sessionRoute = emptyList()
        )
    }

    private fun parseMaintenance(
        rawJson: String?,
        currentOdoKm: Double
    ): Map<String, WidgetMaintEntry> {
        val result = LinkedHashMap<String, WidgetMaintEntry>()
        for ((id, defaultName, defaultInterval) in defaultMaintenanceSpecs) {
            result[id] = WidgetMaintEntry(
                id = id,
                name = defaultName,
                urgency = computeUrgency(
                    enabled = true,
                    intervalKm = defaultInterval,
                    lastServiceKm = 0.0,
                    currentOdoKm = currentOdoKm
                )
            )
        }
        if (rawJson.isNullOrBlank()) return result

        try {
            val arr = JSONArray(rawJson)
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                val id = obj.optString("id", "")
                if (id.isEmpty() || !result.containsKey(id)) continue
                val fallback = result[id]!!
                val name = obj.optString("name", fallback.name).ifBlank { fallback.name }
                val intervalKm = obj.optDouble("intervalKm", 2500.0)
                val lastServiceKm = obj.optDouble("lastServiceKm", 0.0)
                val enabled = obj.optBoolean("enabled", true)
                result[id] = WidgetMaintEntry(
                    id = id,
                    name = name,
                    urgency = computeUrgency(
                        enabled = enabled,
                        intervalKm = intervalKm,
                        lastServiceKm = lastServiceKm,
                        currentOdoKm = currentOdoKm
                    )
                )
            }
        } catch (_: Exception) {
        }
        return result
    }

    private fun computeUrgency(
        enabled: Boolean,
        intervalKm: Double,
        lastServiceKm: Double,
        currentOdoKm: Double
    ): WidgetMaintUrgency {
        if (!enabled) return WidgetMaintUrgency.DISABLED
        if (!intervalKm.isFinite() || intervalKm <= 0.0) return WidgetMaintUrgency.DISABLED
        val safeLast = if (lastServiceKm.isFinite() && lastServiceKm >= 0.0) lastServiceKm else 0.0
        val used = max(0.0, currentOdoKm - safeLast)
        val remaining = intervalKm - used
        val ratio = remaining / intervalKm
        if (ratio < 0.10) return WidgetMaintUrgency.OVERDUE
        if (ratio <= 0.30) return WidgetMaintUrgency.DUE_SOON
        return WidgetMaintUrgency.SAFE
    }

    private fun parseRouteCoordinates(rawJson: String?): List<Pair<Double, Double>> {
        if (rawJson.isNullOrBlank()) return emptyList()
        return try {
            parseRouteArray(JSONArray(rawJson))
        } catch (_: Exception) {
            emptyList()
        }
    }

    private fun parseRouteArray(arr: JSONArray): List<Pair<Double, Double>> {
        val list = ArrayList<Pair<Double, Double>>(arr.length())
        for (i in 0 until arr.length()) {
            val pt = arr.optJSONArray(i) ?: continue
            if (pt.length() >= 2) {
                val lon = pt.optDouble(0, Double.NaN)
                val lat = pt.optDouble(1, Double.NaN)
                if (lon.isFinite() && lat.isFinite() &&
                    lon in -180.0..180.0 && lat in -90.0..90.0
                ) {
                    list.add(Pair(lon, lat))
                }
            }
        }
        return list
    }

    fun formatOdometerValue(totalMeters: Double, useMiles: Boolean): String {
        val km = totalMeters / 1000.0
        val converted = if (useMiles) km * 0.621371 else km
        val safe = if (converted.isFinite() && converted >= 0.0) converted else 0.0
        if (safe >= 100000.0) {
            return groupThousands(safe.roundToLong().toString())
        }
        val formatted = String.format(Locale.US, "%.1f", safe)
        val parts = formatted.split('.')
        val intPart = groupThousands(parts[0])
        return if (parts.size >= 2) "$intPart,${parts[1]}" else intPart
    }

    fun formatDistanceBadge(distanceMeters: Double, useMiles: Boolean): String {
        val km = distanceMeters / 1000.0
        val converted = if (useMiles) km * 0.621371 else km
        val safe = if (converted.isFinite() && converted >= 0.0) converted else 0.0
        val unit = if (useMiles) "mi" else "km"
        val pattern = if (safe >= 100.0) "%.1f" else "%.2f"
        val formatted = String.format(Locale.US, pattern, safe)
        val parts = formatted.split('.')
        val intPart = groupThousands(parts[0])
        return if (parts.size >= 2) "$intPart,${parts[1]} $unit" else "$intPart $unit"
    }

    private fun groupThousands(digits: String): String {
        if (digits.length <= 3) return digits
        val sb = StringBuilder(digits.length + digits.length / 3)
        val first = digits.length % 3
        if (first > 0) {
            sb.append(digits, 0, first)
        }
        var idx = first
        while (idx < digits.length) {
            if (sb.isNotEmpty()) sb.append('.')
            sb.append(digits, idx, idx + 3)
            idx += 3
        }
        return sb.toString()
    }

    private fun buildSmallRemoteViews(
        context: Context,
        snapshot: WidgetStateSnapshot
    ): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.odo_widget_small)
        val bgRes = if (snapshot.highContrast) {
            R.drawable.odo_widget_bg_hc
        } else {
            R.drawable.odo_widget_bg
        }
        views.setInt(R.id.widget_small_root, "setBackgroundResource", bgRes)

        val odoStr = formatOdometerValue(snapshot.totalMeters, snapshot.useMiles)
        val unitStr = if (snapshot.useMiles) "mi" else "km"
        views.setTextViewText(R.id.widget_small_odo_value, odoStr)
        views.setTextViewText(R.id.widget_small_odo_unit, unitStr)
        views.setContentDescription(
            R.id.widget_small_odo_area,
            "Odometer $odoStr $unitStr. Ketuk untuk membuka Dashboard."
        )

        val session = snapshot.sessionSelection
        val sessionDist = formatDistanceBadge(session.sessionDistanceMeters, snapshot.useMiles)
        val warning = snapshot.autoTracking && !snapshot.gpsAvailable
        views.setImageViewResource(
            R.id.widget_small_gps_dot,
            when {
                warning -> R.drawable.odo_widget_dot_danger
                snapshot.autoTracking -> R.drawable.odo_widget_dot_active
                else -> R.drawable.odo_widget_dot_muted
            }
        )
        val label = when {
            snapshot.autoTracking -> "Auto • $sessionDist"
            session.hasCompletedSession -> "Akhir • $sessionDist"
            else -> "Auto OFF"
        }
        views.setTextViewText(R.id.widget_small_gps_label, label)
        views.setTextColor(
            R.id.widget_small_gps_label,
            if (warning) COLOR_DANGER else COLOR_SECONDARY
        )
        views.setImageViewResource(
            R.id.widget_small_switch_icon,
            if (snapshot.autoTracking) R.drawable.odo_widget_switch_on else R.drawable.odo_widget_switch_off
        )
        views.setContentDescription(
            R.id.widget_small_toggle_area,
            if (warning) "Auto Track ON, GPS tidak tersedia" else label
        )

        val maintSummary = applyMaintenanceIconsFour(
            views = views,
            maintenance = snapshot.maintenance,
            oilIconId = R.id.widget_small_icon_oil,
            oilBadgeId = R.id.widget_small_badge_oil,
            brakeIconId = R.id.widget_small_icon_brake,
            brakeBadgeId = R.id.widget_small_badge_brake,
            wheelIconId = R.id.widget_small_icon_wheel,
            wheelBadgeId = R.id.widget_small_badge_wheel,
            serviceIconId = R.id.widget_small_icon_service,
            serviceBadgeId = R.id.widget_small_badge_service
        )
        views.setContentDescription(R.id.widget_small_maint_area, maintSummary)

        views.setOnClickPendingIntent(
            R.id.widget_small_odo_area,
            buildLaunchPendingIntent(context, 7101, NAV_DASHBOARD)
        )
        views.setOnClickPendingIntent(
            R.id.widget_small_maint_area,
            buildLaunchPendingIntent(context, 7102, NAV_MAINTENANCE)
        )
        views.setOnClickPendingIntent(
            R.id.widget_small_toggle_area,
            buildBroadcastPendingIntent(
                context,
                OdoWidgetSmallProvider::class.java,
                ACTION_TOGGLE_AUTO_TRACKING,
                7103
            )
        )

        return views
    }

    private fun buildLargeRemoteViews(
        context: Context,
        snapshot: WidgetStateSnapshot,
        options: Bundle?,
        allowNetworkTiles: Boolean
    ): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.widget_moto_odo_4x2)
        val bgRes = if (snapshot.highContrast) {
            R.drawable.odo_widget_bg_hc
        } else {
            R.drawable.odo_widget_bg
        }
        views.setInt(R.id.widget_large_root, "setBackgroundResource", bgRes)

        val brandText = if (snapshot.bikeName.equals("Motor Utama", ignoreCase = true)) {
            "MOTO ODO"
        } else {
            snapshot.bikeName.uppercase(Locale.ROOT)
        }
        views.setTextViewText(R.id.widget_large_brand, brandText)

        // Total Odometer & Trip A tetap murni (tidak digantikan oleh jarak sesi Auto Track)
        val odoStr = formatOdometerValue(snapshot.totalMeters, snapshot.useMiles)
        val unitStr = if (snapshot.useMiles) "mi" else "km"
        views.setTextViewText(R.id.widget_large_odo_value, odoStr)
        views.setTextViewText(R.id.widget_large_odo_unit, unitStr)

        val tripAStr = formatOdometerValue(snapshot.tripAMeters, snapshot.useMiles)
        views.setTextViewText(R.id.widget_large_trip_a, "Trip A  •  $tripAStr $unitStr")
        views.setContentDescription(
            R.id.widget_large_odo_area,
            "Odometer $odoStr $unitStr, Trip A $tripAStr $unitStr. Ketuk untuk membuka Dashboard."
        )

        val session = snapshot.sessionSelection
        val sessionDistShort = formatDistanceBadge(session.sessionDistanceMeters, snapshot.useMiles)
        val warning = snapshot.autoTracking && !snapshot.gpsAvailable

        val pill = when {
            warning -> R.drawable.odo_widget_auto_pill_warning
            snapshot.autoTracking -> R.drawable.odo_widget_auto_pill_on
            else -> R.drawable.odo_widget_auto_pill_off
        }
        val dot = when {
            warning -> R.drawable.odo_widget_dot_danger
            snapshot.autoTracking -> R.drawable.odo_widget_dot_active
            else -> R.drawable.odo_widget_dot_muted
        }
        val stateText = when {
            snapshot.autoTracking -> "ON • $sessionDistShort"
            session.hasCompletedSession -> "OFF • $sessionDistShort"
            else -> "OFF"
        }
        val stateColor = when {
            warning -> COLOR_DANGER
            snapshot.autoTracking -> COLOR_ACTIVE
            session.hasCompletedSession -> COLOR_SECONDARY
            else -> COLOR_MUTED
        }

        views.setInt(R.id.widget_large_auto_toggle, "setBackgroundResource", pill)
        views.setImageViewResource(R.id.widget_large_auto_dot, dot)
        views.setTextViewText(R.id.widget_large_auto_label, "Auto Track")
        views.setTextViewText(R.id.widget_large_auto_state, stateText)
        views.setTextColor(R.id.widget_large_auto_state, stateColor)
        views.setContentDescription(
            R.id.widget_large_auto_toggle,
            if (warning) {
                "Auto Track ON, GPS tidak tersedia"
            } else if (snapshot.autoTracking) {
                "Auto Track ON ($sessionDistShort). Ketuk untuk mengakhiri sesi."
            } else {
                "Auto Track OFF. Ketuk untuk memulai sesi baru."
            }
        )

        val maintSummary = applyMaintenanceIconsThree(
            views = views,
            maintenance = snapshot.maintenance,
            oilIconId = R.id.widget_large_icon_oil,
            oilBadgeId = R.id.widget_large_badge_oil,
            brakeIconId = R.id.widget_large_icon_brake,
            brakeBadgeId = R.id.widget_large_badge_brake,
            serviceIconId = R.id.widget_large_icon_service,
            serviceBadgeId = R.id.widget_large_badge_service
        )
        views.setContentDescription(R.id.widget_large_maint_area, maintSummary)

        val widgetWidthDp = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, 320)
            ?.takeIf { it > 0 } ?: 320
        val widgetHeightDp = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 144)
            ?.takeIf { it > 0 } ?: 144
        val mapWidthDp = ((widgetWidthDp - 24) * 0.50).roundToInt().coerceIn(124, 260)
        val mapHeightDp = (widgetHeightDp - 18).coerceIn(108, 224)

        val mapBitmap = renderAutoTrackRoadMapBitmap(
            context = context,
            widthDp = mapWidthDp,
            heightDp = mapHeightDp,
            session = session,
            useMiles = snapshot.useMiles,
            lastLon = snapshot.lastLon,
            lastLat = snapshot.lastLat,
            lastHeadingDeg = snapshot.lastHeadingDeg,
            zoomBias = snapshot.mapZoomBias,
            highContrast = snapshot.highContrast,
            allowNetworkTiles = allowNetworkTiles
        )
        views.setImageViewBitmap(R.id.widget_large_map_image, mapBitmap)

        // Tap Kiri -> Dashboard
        val dashboardIntent = buildLaunchPendingIntent(context, 7201, NAV_DASHBOARD)
        views.setOnClickPendingIntent(R.id.widget_large_left_panel, dashboardIntent)
        views.setOnClickPendingIntent(R.id.widget_large_odo_area, dashboardIntent)
        views.setOnClickPendingIntent(R.id.widget_large_maint_area, dashboardIntent)

        // Tap Peta Kanan -> Detail sesi terakhir bila OFF, atau Riwayat bila ON
        val mapNavTarget = if (!session.isSessionActive && !session.sessionId.isNullOrBlank()) {
            "trip:${session.sessionId}"
        } else {
            NAV_HISTORY
        }
        views.setOnClickPendingIntent(
            R.id.widget_large_map_area,
            buildLaunchPendingIntent(context, 7203, mapNavTarget)
        )
        views.setOnClickPendingIntent(
            R.id.widget_large_auto_toggle,
            buildBroadcastPendingIntent(
                context,
                MotoOdoWidgetProvider::class.java,
                ACTION_TOGGLE_AUTO_TRACKING,
                7208
            )
        )
        views.setOnClickPendingIntent(
            R.id.widget_large_map_zoom_in,
            buildBroadcastPendingIntent(
                context,
                MotoOdoWidgetProvider::class.java,
                ACTION_MAP_ZOOM_IN,
                7205
            )
        )
        views.setOnClickPendingIntent(
            R.id.widget_large_map_zoom_out,
            buildBroadcastPendingIntent(
                context,
                MotoOdoWidgetProvider::class.java,
                ACTION_MAP_ZOOM_OUT,
                7206
            )
        )
        views.setOnClickPendingIntent(
            R.id.widget_large_map_locate,
            buildBroadcastPendingIntent(
                context,
                MotoOdoWidgetProvider::class.java,
                ACTION_MAP_LOCATE,
                7207
            )
        )

        return views
    }

    /**
     * Merender Peta Jalan Vektor Asli (OpenFreeMap MVT) + Garis Rute GPS Sesi Auto Track:
     * - Proyeksi 2D North-Up Web Mercator presisi tanpa bergantung pada sensor kompas HP di background.
     * - Saat Auto Track ON: merender jalan asli di sekitar posisi GPS motor + garis rute sesi hari ini
     *   yang memanjang seiring motor bergerak, dengan badge "AUTO • <jarak>" dan jam update.
     * - Saat Auto Track OFF: merender jalan asli + garis rute utuh sesi Auto Track terakhir yang selesai,
     *   lengkap dengan panah awal (▲), titik akhir (●), dan badge "AKHIR • <jarak>".
     */
    fun renderAutoTrackRoadMapBitmap(
        context: Context,
        widthDp: Int,
        heightDp: Int,
        session: WidgetAutoTrackSelection,
        useMiles: Boolean = false,
        lastLon: Double? = null,
        lastLat: Double? = null,
        lastHeadingDeg: Double = 0.0,
        zoomBias: Int = 0,
        highContrast: Boolean = false,
        allowNetworkTiles: Boolean = true
    ): Bitmap {
        val density = context.resources.displayMetrics.density.coerceIn(1.2f, 2.75f)
        val widthPx = (widthDp * density).roundToInt().coerceIn(148, 640)
        val heightPx = (heightDp * density).roundToInt().coerceIn(112, 480)
        val cornerPx = 14f * density
        val w = widthPx.toFloat()
        val h = heightPx.toFloat()

        val sampledRoute = downsampleRoute(session.sessionRoute, 240)
        val viewport = WidgetVectorTileManager.computeViewport(
            widthPx = widthPx,
            heightPx = heightPx,
            route = sampledRoute,
            liveLon = lastLon,
            liveLat = lastLat,
            isSessionActive = session.isSessionActive,
            zoomBias = zoomBias
        )
        val tiles = WidgetVectorTileManager.loadTilesForViewport(
            context = context,
            viewport = viewport,
            allowNetwork = allowNetworkTiles
        )

        val bitmap = Bitmap.createBitmap(widthPx, heightPx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)

        val cardRect = RectF(0f, 0f, w, h)
        val clipPath = Path().apply {
            addRoundRect(cardRect, cornerPx, cornerPx, Path.Direction.CW)
        }
        val saveCount = canvas.save()
        canvas.clipPath(clipPath)

        // 1. Latar peta gelap matte (#181C26)
        canvas.drawRect(
            cardRect,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = COLOR_MAP_BG
            }
        )

        // 2. Gambar peta jalan vektor asli OpenFreeMap (Taman, Air, Gedung, dan Jaringan Jalan)
        if (tiles.isNotEmpty()) {
            drawVectorMapTiles(canvas, tiles, viewport.viewZoom, density, w, h)
        } else {
            drawSubtleOfflineCoordinateGrid(canvas, w, h, density)
        }

        // 3. Kumpulkan titik rute GPS sesi Auto Track
        val routeCoords = ArrayList<Pair<Double, Double>>(sampledRoute.size + 1)
        routeCoords.addAll(sampledRoute)
        if (session.isSessionActive &&
            lastLon != null && lastLat != null &&
            lastLon.isFinite() && lastLat.isFinite()
        ) {
            val tail = routeCoords.lastOrNull()
            if (tail == null || tail.first != lastLon || tail.second != lastLat) {
                routeCoords.add(Pair(lastLon, lastLat))
            }
        }

        val screenPts = routeCoords.map { (lon, lat) -> viewport.lonLatToScreen(lon, lat) }

        // 4. Gambar garis rute GPS & marker awal/akhir/live motor
        if (screenPts.size >= 2) {
            val routePath = buildLinearPolylinePath(screenPts)

            canvas.drawPath(
                routePath,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.STROKE
                    strokeWidth = 8.2f * density
                    strokeCap = Paint.Cap.ROUND
                    strokeJoin = Paint.Join.ROUND
                    color = COLOR_PINK_OUTER
                }
            )
            canvas.drawPath(
                routePath,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.STROKE
                    strokeWidth = 3.6f * density
                    strokeCap = Paint.Cap.ROUND
                    strokeJoin = Paint.Join.ROUND
                    color = COLOR_PINK_CORE
                }
            )

            val (sx, sy) = screenPts.first()
            val (ex, ey) = screenPts.last()

            if (session.isSessionActive) {
                drawOriginDotMarker(canvas, sx, sy, density)
                val segHeading = computeScreenSegmentHeadingDeg(screenPts, fallbackHeadingDeg = lastHeadingDeg)
                drawLiveMotorcycleMarker(canvas, ex, ey, segHeading, density, isLive = true)
            } else {
                val startHeading = computeStartSegmentHeadingDeg(screenPts)
                drawLiveMotorcycleMarker(canvas, sx, sy, startHeading, density, isLive = false)
                drawDestinationPinkDot(canvas, ex, ey, density)
            }
        } else {
            val anchorPt = when {
                screenPts.isNotEmpty() -> screenPts.last()
                lastLon != null && lastLat != null && lastLon.isFinite() && lastLat.isFinite() ->
                    viewport.lonLatToScreen(lastLon, lastLat)
                else -> Pair(w * 0.5f, h * 0.52f)
            }
            drawLiveMotorcycleMarker(
                canvas = canvas,
                cx = anchorPt.first,
                cy = anchorPt.second,
                headingDeg = lastHeadingDeg,
                density = density,
                isLive = session.isSessionActive
            )
        }

        // 5. Badge Pojok Kiri Atas: Jarak khusus sesi Auto Track (AUTO • x,xx km vs AKHIR • x,xx km)
        val distStr = formatDistanceBadge(session.sessionDistanceMeters, useMiles)
        val badgeLabel = when {
            session.isSessionActive -> "AUTO • $distStr"
            session.hasCompletedSession -> "AKHIR • $distStr"
            else -> "AUTO OFF • $distStr"
        }
        drawTopLeftSessionBadge(
            canvas = canvas,
            label = badgeLabel,
            isActive = session.isSessionActive,
            density = density,
            maxRightPx = w - 34f * density
        )

        // 6. Badge Pojok Kanan Atas: Kompas Utara (N) North-Up stabil
        drawNorthCompassBadge(canvas, w, density)

        // 7. Indikator jam refresh berkala di Pojok Kanan Bawah saat Auto Track aktif
        if (session.isSessionActive) {
            val timeStr = SimpleDateFormat("HH:mm", Locale.US).format(Date())
            drawBottomRightTimestamp(canvas, w, h, timeStr, density)
        }

        canvas.restoreToCount(saveCount)

        val strokeW = max(1f, 1f * density)
        val half = strokeW / 2f
        val borderRect = RectF(half, half, widthPx - half, heightPx - half)
        canvas.drawRoundRect(
            borderRect,
            cornerPx,
            cornerPx,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = strokeW
                color = if (highContrast) COLOR_BORDER_HC else COLOR_BORDER
            }
        )

        return bitmap
    }

    private fun drawVectorMapTiles(
        canvas: Canvas,
        tiles: List<PositionedWidgetTile>,
        viewZoom: Double,
        density: Float,
        canvasW: Float,
        canvasH: Float
    ) {
        val path = Path()
        val margin = 24f * density

        val parkPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            color = COLOR_MAP_PARK
        }
        val waterFillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            color = COLOR_MAP_WATER
        }
        val waterwayPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 1.6f * density
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
            color = COLOR_MAP_WATER
        }
        val bldgFillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            color = COLOR_MAP_BUILDING_FILL
        }
        val bldgStrokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 0.65f * density
            color = COLOR_MAP_BUILDING_EDGE
        }

        val zoomScale = 1.32.pow((viewZoom - 14.5).coerceIn(-3.0, 2.5)).toFloat()
        val minorFillW = (1.55f * zoomScale * density).coerceIn(0.9f * density, 5.2f * density)
        val minorCaseW = minorFillW + 1.1f * density
        val majorFillW = (2.65f * zoomScale * density).coerceIn(1.5f * density, 7.8f * density)
        val majorCaseW = majorFillW + 1.4f * density
        val hwyFillW = (3.65f * zoomScale * density).coerceIn(2.1f * density, 10.0f * density)
        val hwyCaseW = hwyFillW + 1.7f * density

        fun makeRoadPaint(color: Int, widthPx: Float) = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = widthPx
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
            this.color = color
        }

        val minorCasePaint = makeRoadPaint(COLOR_ROAD_MINOR_CASING, minorCaseW)
        val majorCasePaint = makeRoadPaint(COLOR_ROAD_MAJOR_CASING, majorCaseW)
        val hwyCasePaint = makeRoadPaint(COLOR_ROAD_HWY_CASING, hwyCaseW)

        val minorFillPaint = makeRoadPaint(COLOR_ROAD_MINOR_FILL, minorFillW)
        val majorFillPaint = makeRoadPaint(COLOR_ROAD_MAJOR_FILL, majorFillW)
        val hwyFillPaint = makeRoadPaint(COLOR_ROAD_HWY_FILL, hwyFillW)

        fun appendRingList(
            rings: List<FloatArray>,
            left: Float,
            top: Float,
            size: Float,
            closeRing: Boolean,
            targetPath: Path
        ) {
            for (coords in rings) {
                if (coords.size < 4) continue
                var minX = Float.POSITIVE_INFINITY
                var maxX = Float.NEGATIVE_INFINITY
                var minY = Float.POSITIVE_INFINITY
                var maxY = Float.NEGATIVE_INFINITY
                var idx = 0
                while (idx + 1 < coords.size) {
                    val sx = left + coords[idx] * size
                    val sy = top + coords[idx + 1] * size
                    if (sx < minX) minX = sx
                    if (sx > maxX) maxX = sx
                    if (sy < minY) minY = sy
                    if (sy > maxY) maxY = sy
                    idx += 2
                }
                if (maxX < -margin || minX > canvasW + margin || maxY < -margin || minY > canvasH + margin) {
                    continue
                }
                targetPath.moveTo(left + coords[0] * size, top + coords[1] * size)
                var j = 2
                while (j + 1 < coords.size) {
                    targetPath.lineTo(left + coords[j] * size, top + coords[j + 1] * size)
                    j += 2
                }
                if (closeRing) targetPath.close()
            }
        }

        path.reset()
        for (pt in tiles) {
            appendRingList(pt.tile.parkRings, pt.screenLeft, pt.screenTop, pt.screenSize, true, path)
        }
        if (!path.isEmpty) canvas.drawPath(path, parkPaint)

        path.reset()
        for (pt in tiles) {
            appendRingList(pt.tile.waterRings, pt.screenLeft, pt.screenTop, pt.screenSize, true, path)
        }
        if (!path.isEmpty) canvas.drawPath(path, waterFillPaint)

        path.reset()
        for (pt in tiles) {
            appendRingList(pt.tile.waterwayLines, pt.screenLeft, pt.screenTop, pt.screenSize, false, path)
        }
        if (!path.isEmpty) canvas.drawPath(path, waterwayPaint)

        if (viewZoom >= 14.0) {
            path.reset()
            for (pt in tiles) {
                appendRingList(pt.tile.buildingRings, pt.screenLeft, pt.screenTop, pt.screenSize, true, path)
            }
            if (!path.isEmpty) {
                canvas.drawPath(path, bldgFillPaint)
                canvas.drawPath(path, bldgStrokePaint)
            }
        }

        val minorPath = Path()
        val majorPath = Path()
        val hwyPath = Path()
        for (pt in tiles) {
            if (viewZoom >= 12.2) {
                appendRingList(pt.tile.minorRoads, pt.screenLeft, pt.screenTop, pt.screenSize, false, minorPath)
            }
            appendRingList(pt.tile.majorRoads, pt.screenLeft, pt.screenTop, pt.screenSize, false, majorPath)
            appendRingList(pt.tile.highwayRoads, pt.screenLeft, pt.screenTop, pt.screenSize, false, hwyPath)
        }

        if (!minorPath.isEmpty) canvas.drawPath(minorPath, minorCasePaint)
        if (!majorPath.isEmpty) canvas.drawPath(majorPath, majorCasePaint)
        if (!hwyPath.isEmpty) canvas.drawPath(hwyPath, hwyCasePaint)

        if (!minorPath.isEmpty) canvas.drawPath(minorPath, minorFillPaint)
        if (!majorPath.isEmpty) canvas.drawPath(majorPath, majorFillPaint)
        if (!hwyPath.isEmpty) canvas.drawPath(hwyPath, hwyFillPaint)
    }

    private fun drawSubtleOfflineCoordinateGrid(
        canvas: Canvas,
        w: Float,
        h: Float,
        density: Float
    ) {
        val gridPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 0.8f * density
            color = 0x263E465C
        }
        val step = 26f * density
        var x = step
        while (x < w) {
            canvas.drawLine(x, 0f, x, h, gridPaint)
            x += step
        }
        var y = step
        while (y < h) {
            canvas.drawLine(0f, y, w, y, gridPaint)
            y += step
        }
    }

    private fun buildLinearPolylinePath(pts: List<Pair<Float, Float>>): Path {
        val path = Path()
        if (pts.isEmpty()) return path
        path.moveTo(pts[0].first, pts[0].second)
        for (i in 1 until pts.size) {
            path.lineTo(pts[i].first, pts[i].second)
        }
        return path
    }

    private fun computeScreenSegmentHeadingDeg(
        pts: List<Pair<Float, Float>>,
        fallbackHeadingDeg: Double
    ): Double {
        if (pts.size >= 2) {
            val end = pts.last()
            for (i in pts.size - 2 downTo 0) {
                val dx = (end.first - pts[i].first).toDouble()
                val dy = (end.second - pts[i].second).toDouble()
                if (dx * dx + dy * dy >= 9.0) {
                    val deg = Math.toDegrees(atan2(dx, -dy))
                    return ((deg % 360.0) + 360.0) % 360.0
                }
            }
        }
        return fallbackHeadingDeg
    }

    private fun computeStartSegmentHeadingDeg(pts: List<Pair<Float, Float>>): Double {
        if (pts.size >= 2) {
            val start = pts.first()
            for (i in 1 until pts.size) {
                val dx = (pts[i].first - start.first).toDouble()
                val dy = (pts[i].second - start.second).toDouble()
                if (dx * dx + dy * dy >= 9.0) {
                    val deg = Math.toDegrees(atan2(dx, -dy))
                    return ((deg % 360.0) + 360.0) % 360.0
                }
            }
        }
        return 0.0
    }

    private fun drawOriginDotMarker(
        canvas: Canvas,
        cx: Float,
        cy: Float,
        density: Float
    ) {
        canvas.drawCircle(
            cx,
            cy,
            4.8f * density,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = COLOR_START_DARK
            }
        )
        canvas.drawCircle(
            cx,
            cy,
            3.3f * density,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = 0xFFFFFFFF.toInt()
            }
        )
    }

    private fun drawDestinationPinkDot(
        canvas: Canvas,
        cx: Float,
        cy: Float,
        density: Float
    ) {
        canvas.drawCircle(
            cx,
            cy,
            7.8f * density,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = COLOR_PINK_OUTER
            }
        )
        canvas.drawCircle(
            cx,
            cy,
            5.3f * density,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = COLOR_START_DARK
            }
        )
        canvas.drawCircle(
            cx,
            cy,
            3.9f * density,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = COLOR_PINK_CORE
            }
        )
    }

    private fun drawLiveMotorcycleMarker(
        canvas: Canvas,
        cx: Float,
        cy: Float,
        headingDeg: Double,
        density: Float,
        isLive: Boolean
    ) {
        val radius = 9.4f * density
        if (isLive) {
            canvas.drawCircle(
                cx,
                cy,
                radius + 4.2f * density,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.FILL
                    color = 0x3849CDA5
                }
            )
        }
        canvas.drawCircle(
            cx,
            cy + 1.2f * density,
            radius + 0.8f * density,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = 0x66000000
            }
        )
        canvas.drawCircle(
            cx,
            cy,
            radius,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = COLOR_START_DARK
            }
        )
        canvas.drawCircle(
            cx,
            cy,
            radius,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 1.4f * density
                color = if (isLive) COLOR_ACTIVE else 0xD9F1F5F4.toInt()
            }
        )

        val save = canvas.save()
        canvas.translate(cx, cy)
        canvas.rotate(headingDeg.toFloat())
        val s = radius * 0.56f
        val arrowPath = Path().apply {
            moveTo(0f, -s * 1.08f)
            lineTo(s * 0.84f, s * 0.86f)
            lineTo(0f, s * 0.34f)
            lineTo(-s * 0.84f, s * 0.86f)
            close()
        }
        canvas.drawPath(
            arrowPath,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = 0xFFFFFFFF.toInt()
            }
        )
        canvas.restoreToCount(save)
    }

    private fun drawTopLeftSessionBadge(
        canvas: Canvas,
        label: String,
        isActive: Boolean,
        density: Float,
        maxRightPx: Float
    ) {
        var textPx = 9.4f * density
        val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = COLOR_TEXT
            textSize = textPx
            isFakeBoldText = true
        }
        val dotSpace = 11f * density
        val padH = 6.5f * density
        var textW = textPaint.measureText(label)
        val maxBoxW = (maxRightPx - 6.5f * density).coerceAtLeast(60f * density)

        if (dotSpace + textW + padH * 2f > maxBoxW) {
            textPx = 8.2f * density
            textPaint.textSize = textPx
            textW = textPaint.measureText(label)
        }

        val boxW = min(maxBoxW, dotSpace + textW + padH * 2f)
        val rect = RectF(
            6.5f * density,
            6.5f * density,
            6.5f * density + boxW,
            6.5f * density + 18.5f * density
        )
        canvas.drawRoundRect(
            rect,
            8f * density,
            8f * density,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = 0xE0111318.toInt()
            }
        )
        canvas.drawRoundRect(
            rect,
            8f * density,
            8f * density,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 0.85f * density
                color = if (isActive) 0x8049CDA5.toInt() else 0x40FF5CB8
            }
        )

        val dotCx = rect.left + padH + 2.6f * density
        val dotCy = rect.centerY()
        canvas.drawCircle(
            dotCx,
            dotCy,
            2.8f * density,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = if (isActive) COLOR_ACTIVE else COLOR_PINK_CORE
            }
        )

        val save = canvas.save()
        canvas.clipRect(rect.left + padH + dotSpace - 2f * density, rect.top, rect.right - 4f * density, rect.bottom)
        canvas.drawText(
            label,
            rect.left + padH + dotSpace - 1f * density,
            rect.bottom - 5.3f * density,
            textPaint
        )
        canvas.restoreToCount(save)
    }

    private fun drawNorthCompassBadge(
        canvas: Canvas,
        canvasW: Float,
        density: Float
    ) {
        val compRadius = 10.0f * density
        val compCx = canvasW - compRadius - 6.5f * density
        val compCy = compRadius + 6.5f * density
        canvas.drawCircle(
            compCx,
            compCy,
            compRadius,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = 0xE0111318.toInt()
            }
        )
        canvas.drawCircle(
            compCx,
            compCy,
            compRadius,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 1.0f * density
                color = 0x52F1F5F4
            }
        )
        canvas.drawCircle(
            compCx,
            compCy - compRadius + 2.1f * density,
            1.3f * density,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = COLOR_LIVE_RED
            }
        )
        val nPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFFFFFFFF.toInt()
            textSize = 9.0f * density
            isFakeBoldText = true
            textAlign = Paint.Align.CENTER
        }
        canvas.drawText("N", compCx, compCy + 3.3f * density, nPaint)
    }

    private fun drawBottomRightTimestamp(
        canvas: Canvas,
        canvasW: Float,
        canvasH: Float,
        timeStr: String,
        density: Float
    ) {
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = COLOR_SECONDARY
            textSize = 7.8f * density
            isFakeBoldText = true
        }
        val tw = paint.measureText(timeStr)
        val rect = RectF(
            canvasW - tw - 14f * density,
            canvasH - 19f * density,
            canvasW - 5.5f * density,
            canvasH - 5.5f * density
        )
        canvas.drawRoundRect(
            rect,
            6f * density,
            6f * density,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = 0xCC111318.toInt()
            }
        )
        canvas.drawText(
            timeStr,
            rect.left + 4.2f * density,
            rect.bottom - 3.6f * density,
            paint
        )
    }

    private fun applyMaintenanceIconsThree(
        views: RemoteViews,
        maintenance: Map<String, WidgetMaintEntry>,
        oilIconId: Int,
        oilBadgeId: Int,
        brakeIconId: Int,
        brakeBadgeId: Int,
        serviceIconId: Int,
        serviceBadgeId: Int
    ): String {
        val bindings = listOf(
            Triple("oil", oilIconId, oilBadgeId),
            Triple("brake", brakeIconId, brakeBadgeId),
            Triple("service", serviceIconId, serviceBadgeId)
        )
        val descriptions = ArrayList<String>(3)
        for ((key, iconId, badgeId) in bindings) {
            val entry = maintenance[key]
            val urgency = entry?.urgency ?: WidgetMaintUrgency.SAFE
            val label = entry?.name ?: key
            when (urgency) {
                WidgetMaintUrgency.DISABLED -> {
                    views.setInt(iconId, "setImageAlpha", 110)
                    views.setInt(iconId, "setColorFilter", COLOR_MUTED)
                    views.setViewVisibility(badgeId, View.GONE)
                    descriptions.add("$label nonaktif")
                }
                WidgetMaintUrgency.SAFE -> {
                    views.setInt(iconId, "setImageAlpha", 255)
                    views.setInt(iconId, "setColorFilter", COLOR_ACTIVE)
                    views.setViewVisibility(badgeId, View.GONE)
                    descriptions.add("$label aman")
                }
                WidgetMaintUrgency.DUE_SOON -> {
                    views.setInt(iconId, "setImageAlpha", 255)
                    views.setInt(iconId, "setColorFilter", COLOR_WARNING)
                    views.setImageViewResource(badgeId, R.drawable.odo_widget_dot_warning)
                    views.setViewVisibility(badgeId, View.VISIBLE)
                    descriptions.add("$label mendekati jadwal servis")
                }
                WidgetMaintUrgency.OVERDUE -> {
                    views.setInt(iconId, "setImageAlpha", 255)
                    views.setInt(iconId, "setColorFilter", COLOR_DANGER)
                    views.setImageViewResource(badgeId, R.drawable.odo_widget_dot_danger)
                    views.setViewVisibility(badgeId, View.VISIBLE)
                    descriptions.add("$label lewat jadwal servis")
                }
            }
        }
        return "Perawatan motor: ${descriptions.joinToString(", ")}. Ketuk untuk membuka Dashboard."
    }

    private fun applyMaintenanceIconsFour(
        views: RemoteViews,
        maintenance: Map<String, WidgetMaintEntry>,
        oilIconId: Int,
        oilBadgeId: Int,
        brakeIconId: Int,
        brakeBadgeId: Int,
        wheelIconId: Int,
        wheelBadgeId: Int,
        serviceIconId: Int,
        serviceBadgeId: Int
    ): String {
        val bindings = listOf(
            Triple("oil", oilIconId, oilBadgeId),
            Triple("brake", brakeIconId, brakeBadgeId),
            Triple("wheel", wheelIconId, wheelBadgeId),
            Triple("service", serviceIconId, serviceBadgeId)
        )
        val descriptions = ArrayList<String>(4)
        for ((key, iconId, badgeId) in bindings) {
            val entry = maintenance[key]
            val urgency = entry?.urgency ?: WidgetMaintUrgency.SAFE
            val label = entry?.name ?: key
            when (urgency) {
                WidgetMaintUrgency.DISABLED -> {
                    views.setInt(iconId, "setImageAlpha", 90)
                    views.setViewVisibility(badgeId, View.GONE)
                    descriptions.add("$label nonaktif")
                }
                WidgetMaintUrgency.SAFE -> {
                    views.setInt(iconId, "setImageAlpha", 255)
                    views.setViewVisibility(badgeId, View.GONE)
                    descriptions.add("$label aman")
                }
                WidgetMaintUrgency.DUE_SOON -> {
                    views.setInt(iconId, "setImageAlpha", 255)
                    views.setImageViewResource(badgeId, R.drawable.odo_widget_dot_warning)
                    views.setViewVisibility(badgeId, View.VISIBLE)
                    descriptions.add("$label mendekati jadwal servis")
                }
                WidgetMaintUrgency.OVERDUE -> {
                    views.setInt(iconId, "setImageAlpha", 255)
                    views.setImageViewResource(badgeId, R.drawable.odo_widget_dot_danger)
                    views.setViewVisibility(badgeId, View.VISIBLE)
                    descriptions.add("$label lewat jadwal servis")
                }
            }
        }
        return "Perawatan motor: ${descriptions.joinToString(", ")}. Ketuk untuk detail."
    }

    private fun downsampleRoute(
        points: List<Pair<Double, Double>>,
        maxPoints: Int
    ): List<Pair<Double, Double>> {
        if (points.size <= maxPoints) return points
        val out = ArrayList<Pair<Double, Double>>(maxPoints)
        val step = (points.size - 1).toDouble() / (maxPoints - 1).toDouble()
        for (i in 0 until maxPoints - 1) {
            out.add(points[(i * step).roundToInt().coerceIn(0, points.size - 1)])
        }
        out.add(points.last())
        return out
    }

    private fun buildLaunchPendingIntent(
        context: Context,
        requestCode: Int,
        navTarget: String
    ): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            action = Intent.ACTION_VIEW
            data = Uri.parse("motoodo://widget/$navTarget")
            putExtra(EXTRA_NAV_TARGET, navTarget)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        return PendingIntent.getActivity(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun buildBroadcastPendingIntent(
        context: Context,
        providerClass: Class<*>,
        action: String,
        requestCode: Int
    ): PendingIntent {
        val intent = Intent(context, providerClass).apply {
            this.action = action
        }
        return PendingIntent.getBroadcast(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }
}
