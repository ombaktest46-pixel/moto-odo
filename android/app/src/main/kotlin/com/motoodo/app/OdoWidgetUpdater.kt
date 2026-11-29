package com.motoodo.app

import android.Manifest
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.net.Uri
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import androidx.core.content.ContextCompat
import com.google.android.gms.location.LocationServices
import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale
import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.roundToLong
import kotlin.math.sin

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

data class WidgetAllRoutesSelection(
    val latestTripId: String?,
    val totalDistanceMeters: Double,
    val allRoutes: List<List<Pair<Double, Double>>>,
    val displayRoute: List<Pair<Double, Double>> = emptyList(),
    val displayDistanceMeters: Double = 0.0
)

data class WidgetStateSnapshot(
    val totalMeters: Double,
    val tripAMeters: Double,
    val useMiles: Boolean,
    val highContrast: Boolean,
    val autoTracking: Boolean,
    val isRunning: Boolean,
    val isPaused: Boolean,
    val hasLocationPermission: Boolean,
    val bikeName: String,
    val maintenance: Map<String, WidgetMaintEntry>,
    val allRoutes: List<List<Pair<Double, Double>>>,
    val totalRouteDistanceMeters: Double,
    val displayRoute: List<Pair<Double, Double>>,
    val displayDistanceMeters: Double,
    val displayedTripId: String?,
    val lastLon: Double?,
    val lastLat: Double?,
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

    // Palet Vector Map HD Gaya Navigasi Jalan GTA VI (Perspektif Miring / Angled 3D GPS)
    private val COLOR_ACTIVE = 0xFF49CDA5.toInt()
    private val COLOR_GTA_BG = 0xFF181C26.toInt()
    private val COLOR_GTA_BLOCK = 0xFF1E2330.toInt()
    private val COLOR_GTA_ROAD_CASING = 0xFF3E465C.toInt()
    private val COLOR_GTA_ROAD_FILL = 0xFF2E3446.toInt()

    // Garis Rute Neon Pink Menyala (GTA VI GPS Line — 2 Solid Layers Tanpa Blur Berat)
    private val COLOR_PINK_OUTER = 0x4DFF2A9D.toInt() // Layer 1 Outer Glow: #FF2A9D opacity 30%
    private val COLOR_PINK_CORE = 0xFFFF4DB2.toInt()  // Layer 2 Core Neon: #FF4DB2 opacity 100%
    private val COLOR_PINK_HIGHLIGHT = 0xFFFF75C3.toInt()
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
        pendingResult: BroadcastReceiver.PendingResult? = null
    ) {
        val appContext = context.applicationContext
        val manager = AppWidgetManager.getInstance(appContext)
        val snapshot = readSnapshot(appContext)

        val smallComponent = ComponentName(appContext, OdoWidgetSmallProvider::class.java)
        val smallIds = manager.getAppWidgetIds(smallComponent)
        if (smallIds != null && smallIds.isNotEmpty()) {
            for (widgetId in smallIds) {
                val views = buildSmallRemoteViews(appContext, snapshot)
                manager.updateAppWidget(widgetId, views)
            }
        }

        val largeIds = resolveAllLargeWidgetIds(appContext, manager)
        if (largeIds.isNotEmpty()) {
            updateLargeWidgets(appContext, manager, largeIds, pendingResult)
        } else {
            pendingResult?.finish()
        }
    }

    fun updateSmallWidgets(
        context: Context,
        manager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        val appContext = context.applicationContext
        val snapshot = readSnapshot(appContext)
        for (widgetId in appWidgetIds) {
            manager.updateAppWidget(widgetId, buildSmallRemoteViews(appContext, snapshot))
        }
    }

    fun updateLargeWidgets(
        context: Context,
        manager: AppWidgetManager,
        appWidgetIds: IntArray,
        pendingResult: BroadcastReceiver.PendingResult? = null
    ) {
        val appContext = context.applicationContext
        val initialSnapshot = readSnapshot(appContext)
        for (widgetId in appWidgetIds) {
            val options = manager.getAppWidgetOptions(widgetId)
            manager.updateAppWidget(
                widgetId,
                buildLargeRemoteViews(appContext, initialSnapshot, options)
            )
        }

        ensureLastKnownLocationThenRefresh(appContext) {
            try {
                val freshSnapshot = readSnapshot(appContext)
                for (widgetId in appWidgetIds) {
                    val options = manager.getAppWidgetOptions(widgetId)
                    val views = buildLargeRemoteViews(appContext, freshSnapshot, options)
                    manager.updateAppWidget(widgetId, views)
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
        updateAllWidgets(appContext, pendingResult)
    }

    fun handleMapLocateReset(
        context: Context,
        pendingResult: BroadcastReceiver.PendingResult? = null
    ) {
        val appContext = context.applicationContext
        val prefs = appContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().putInt("widgetMapZoomBias", 0).apply()
        ensureLastKnownLocationThenRefresh(appContext, forceQuery = true) {
            updateAllWidgets(appContext, pendingResult)
        }
    }

    private fun ensureLastKnownLocationThenRefresh(
        context: Context,
        forceQuery: Boolean = false,
        onComplete: () -> Unit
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

        if (!hasPerm || (hasCoords && !forceQuery)) {
            onComplete()
            return
        }

        try {
            LocationServices.getFusedLocationProviderClient(context)
                .lastLocation
                .addOnSuccessListener { loc ->
                    if (loc != null && loc.longitude.isFinite() && loc.latitude.isFinite()) {
                        prefs.edit()
                            .putFloat("lastLon", loc.longitude.toFloat())
                            .putFloat("lastLat", loc.latitude.toFloat())
                            .apply()
                    }
                    onComplete()
                }
                .addOnFailureListener {
                    onComplete()
                }
        } catch (_: SecurityException) {
            onComplete()
        } catch (_: Exception) {
            onComplete()
        }
    }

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
        TelemetryService.sink?.success(
            mapOf("autoTracking" to nextAuto)
        )
        updateAllWidgets(appContext, pendingResult)
    }

    fun handleToggleTracking(
        context: Context,
        pendingResult: BroadcastReceiver.PendingResult? = null
    ) {
        val appContext = context.applicationContext
        val prefs = appContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val isRunning = prefs.contains("activeStart")
        val hasPerm = ContextCompat.checkSelfPermission(
            appContext,
            Manifest.permission.ACCESS_FINE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED

        if (isRunning) {
            prefs.edit()
                .remove("activePaused")
                .apply()

            var handledByService = false
            if (TelemetryService.isAlive) {
                try {
                    appContext.startService(
                        Intent(appContext, TelemetryService::class.java).setAction("STOP")
                    )
                    handledByService = true
                } catch (_: Exception) {
                    handledByService = false
                }
            }
            if (!handledByService) {
                finalizeOrphanActiveTrip(prefs)
            }
            TelemetryService.sink?.success(
                mapOf(
                    "running" to false,
                    "paused" to false,
                    "speed" to 0.0
                )
            )
            updateAllWidgets(appContext, pendingResult)
        } else {
            if (!hasPerm) {
                pendingResult?.finish()
                launchActivityTarget(appContext, NAV_START_TRACKING)
                return
            }
            val nowMs = System.currentTimeMillis()
            prefs.edit()
                .putLong("activeStart", nowMs)
                .putBoolean("activePaused", false)
                .apply()

            try {
                ContextCompat.startForegroundService(
                    appContext,
                    Intent(appContext, TelemetryService::class.java)
                )
                TelemetryService.sink?.success(
                    mapOf(
                        "running" to true,
                        "paused" to false
                    )
                )
            } catch (_: Exception) {
                prefs.edit().remove("activeStart").apply()
                launchActivityTarget(appContext, NAV_START_TRACKING)
            }
            updateAllWidgets(appContext, pendingResult)
        }
    }

    private fun finalizeOrphanActiveTrip(prefs: android.content.SharedPreferences) {
        val started = prefs.getLong("activeStart", 0L)
        if (started > 0L) {
            val endMs = max(started, System.currentTimeMillis())
            val elapsedSec = max(1.0, (endMs - started) / 1000.0)
            val dist = prefs.getFloat("activeDistance", 0f).toDouble().coerceAtLeast(0.0)
            val top = prefs.getFloat("activeTop", 0f).toDouble().coerceAtLeast(0.0)
            val routeArr = try {
                JSONArray(prefs.getString("activeRoute", "[]") ?: "[]")
            } catch (_: Exception) {
                JSONArray()
            }
            val history = try {
                JSONArray(prefs.getString("history", "[]") ?: "[]")
            } catch (_: Exception) {
                JSONArray()
            }
            history.put(
                JSONObject()
                    .put("id", "trip_$started")
                    .put("start", started)
                    .put("end", endMs)
                    .put("distance", dist)
                    .put("top", top)
                    .put("average", dist / elapsedSec * 3.6)
                    .put("route", routeArr)
            )
            prefs.edit()
                .putString("history", history.toString())
                .remove("activeStart")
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
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val totalMeters = prefs.getFloat("total", 0f).toDouble().coerceAtLeast(0.0)
        val tripAMeters = prefs.getFloat("tripA", 0f).toDouble().coerceAtLeast(0.0)
        val useMiles = prefs.getBoolean("useMiles", false)
        val highContrast = prefs.getBoolean("highContrast", false)
        val autoTracking = prefs.getBoolean("autoTracking", true)
        val isRunning = prefs.contains("activeStart")
        val isPaused = isRunning && prefs.getBoolean("activePaused", false)
        val hasPerm = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.ACCESS_FINE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        val bikeName = prefs.getString("bikeName", null)
            ?.trim()
            ?.takeIf { it.isNotEmpty() }
            ?: "MOTO ODO"

        val odoKm = totalMeters / 1000.0
        val maintMap = parseMaintenance(prefs.getString("widgetMaintenance", null), odoKm)
        val allSelection = resolveAllRoutesSelection(prefs, isRunning)

        val latestPt = allSelection.allRoutes.lastOrNull()?.lastOrNull()
        val lastLon: Double? = if (prefs.contains("lastLon")) {
            prefs.getFloat("lastLon", 106.82715f).toDouble().takeIf { it.isFinite() }
        } else {
            latestPt?.first
        }
        val lastLat: Double? = if (prefs.contains("lastLat")) {
            prefs.getFloat("lastLat", -6.17539f).toDouble().takeIf { it.isFinite() }
        } else {
            latestPt?.second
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
            hasLocationPermission = hasPerm,
            bikeName = bikeName,
            maintenance = maintMap,
            allRoutes = allSelection.allRoutes,
            totalRouteDistanceMeters = allSelection.totalDistanceMeters,
            displayRoute = allSelection.displayRoute,
            displayDistanceMeters = allSelection.displayDistanceMeters,
            displayedTripId = allSelection.latestTripId,
            lastLon = lastLon,
            lastLat = lastLat,
            mapZoomBias = mapZoomBias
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

    /**
     * Mengambil semua rute & memilih rute navigasi utama yang valid (>= 100 m)
     * agar Widget 4x2 tidak pernah nyangkut di trip uji coba mikro 0,01 km!
     */
    private fun resolveAllRoutesSelection(
        prefs: android.content.SharedPreferences,
        isRunning: Boolean
    ): WidgetAllRoutesSelection {
        val routes = ArrayList<List<Pair<Double, Double>>>()
        var totalDist = 0.0
        var latestTripId: String? = null
        var meaningfulRoute: List<Pair<Double, Double>> = emptyList()
        var meaningfulDist = 0.0
        var longestRoute: List<Pair<Double, Double>> = emptyList()
        var longestDist = 0.0

        val rawHistory = prefs.getString("history", null)
        if (!rawHistory.isNullOrBlank()) {
            try {
                val arr = JSONArray(rawHistory)
                for (i in 0 until arr.length()) {
                    val tripObj = arr.optJSONObject(i) ?: continue
                    val dist = tripObj.optDouble("distance", 0.0).coerceAtLeast(0.0)
                    totalDist += dist
                    val routeArr = tripObj.optJSONArray("route") ?: continue
                    val pts = parseRouteArray(routeArr)
                    if (pts.isNotEmpty()) {
                        routes.add(pts)
                        val id = tripObj.optString("id", "").takeIf { it.isNotEmpty() }
                        if (id != null) {
                            latestTripId = id
                        }
                        if (pts.size >= 2) {
                            // History disimpan kronologis (terbaru di indeks akhir), jadi trip terbaru >= 100m otomatis menggantikan sebelumnya
                            if (dist >= 100.0) {
                                meaningfulRoute = pts
                                meaningfulDist = dist
                            }
                            if (dist >= longestDist) {
                                longestRoute = pts
                                longestDist = dist
                            }
                        }
                    }
                }
            } catch (_: Exception) {
            }
        }

        var displayRoute = if (meaningfulRoute.size >= 2) meaningfulRoute else longestRoute
        var displayDist = if (meaningfulRoute.size >= 2) meaningfulDist else longestDist

        if (isRunning) {
            val activePts = parseRouteCoordinates(prefs.getString("activeRoute", null))
            val activeDist = prefs.getFloat("activeDistance", 0f).toDouble().coerceAtLeast(0.0)
            totalDist += activeDist
            if (activePts.isNotEmpty()) {
                routes.add(activePts)
            }
            if (activePts.size >= 2 && activeDist >= 50.0) {
                displayRoute = activePts
                displayDist = activeDist
            }
        }

        return WidgetAllRoutesSelection(
            latestTripId = latestTripId,
            totalDistanceMeters = totalDist,
            allRoutes = routes,
            displayRoute = displayRoute,
            displayDistanceMeters = displayDist
        )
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

        val trackingActive = snapshot.isRunning ||
            (snapshot.autoTracking && snapshot.hasLocationPermission)
        val dotRes: Int
        val statusLabel: String
        val statusColor: Int
        when {
            snapshot.isRunning && snapshot.isPaused -> {
                dotRes = R.drawable.odo_widget_dot_warning
                statusLabel = "Dijeda"
                statusColor = COLOR_WARNING
            }
            snapshot.isRunning -> {
                dotRes = R.drawable.odo_widget_dot_active
                statusLabel = "Auto"
                statusColor = COLOR_SECONDARY
            }
            trackingActive -> {
                dotRes = R.drawable.odo_widget_dot_active
                statusLabel = "Auto"
                statusColor = COLOR_SECONDARY
            }
            else -> {
                dotRes = R.drawable.odo_widget_dot_muted
                statusLabel = "Auto"
                statusColor = COLOR_MUTED
            }
        }
        views.setImageViewResource(R.id.widget_small_gps_dot, dotRes)
        views.setTextViewText(R.id.widget_small_gps_label, statusLabel)
        views.setTextColor(R.id.widget_small_gps_label, statusColor)
        views.setImageViewResource(
            R.id.widget_small_switch_icon,
            if (trackingActive) R.drawable.odo_widget_switch_on else R.drawable.odo_widget_switch_off
        )
        views.setContentDescription(
            R.id.widget_small_toggle_area,
            if (trackingActive) {
                "Auto Tracking aktif. Ketuk untuk menghentikan pelacakan."
            } else {
                "Auto Tracking nonaktif. Ketuk untuk mengaktifkan pelacakan."
            }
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
                ACTION_TOGGLE_TRACKING,
                7103
            )
        )

        return views
    }

    private fun buildLargeRemoteViews(
        context: Context,
        snapshot: WidgetStateSnapshot,
        options: Bundle?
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

        // Toggle Auto Tracking (sinkron dengan pengaturan Auto Tracking aplikasi)
        if (snapshot.autoTracking) {
            views.setInt(R.id.widget_large_auto_toggle, "setBackgroundResource", R.drawable.odo_widget_auto_pill_on)
            views.setImageViewResource(R.id.widget_large_auto_dot, R.drawable.odo_widget_dot_active)
            views.setTextViewText(R.id.widget_large_auto_state, "ON")
            views.setTextColor(R.id.widget_large_auto_state, COLOR_ACTIVE)
        } else {
            views.setInt(R.id.widget_large_auto_toggle, "setBackgroundResource", R.drawable.odo_widget_auto_pill_off)
            views.setImageViewResource(R.id.widget_large_auto_dot, R.drawable.odo_widget_dot_muted)
            views.setTextViewText(R.id.widget_large_auto_state, "OFF")
            views.setTextColor(R.id.widget_large_auto_state, COLOR_MUTED)
        }
        views.setContentDescription(
            R.id.widget_large_auto_toggle,
            if (snapshot.autoTracking) "Auto Tracking aktif. Ketuk untuk menonaktifkan."
            else "Auto Tracking nonaktif. Ketuk untuk mengaktifkan."
        )

        // Tombol Interaktif GPS ON / OFF — MERAH (#DC2626 / #EF4444) saat GPS/lokasi aktif!
        val gpsPillBgRes: Int
        val gpsDotRes: Int
        val gpsLabel: String
        val gpsTextColor: Int
        when {
            snapshot.isRunning && snapshot.isPaused -> {
                gpsPillBgRes = R.drawable.odo_widget_gps_pill_on
                gpsDotRes = R.drawable.odo_widget_dot_warning
                gpsLabel = "GPS ON  •  Jeda"
                gpsTextColor = COLOR_TEXT
            }
            snapshot.isRunning -> {
                gpsPillBgRes = R.drawable.odo_widget_gps_pill_on
                gpsDotRes = R.drawable.odo_widget_dot_red_live
                gpsLabel = "GPS ON  •  Merekam"
                gpsTextColor = COLOR_TEXT
            }
            else -> {
                gpsPillBgRes = R.drawable.odo_widget_gps_pill_off
                gpsDotRes = R.drawable.odo_widget_dot_muted
                gpsLabel = "GPS OFF"
                gpsTextColor = COLOR_SECONDARY
            }
        }
        views.setInt(R.id.widget_large_gps_toggle, "setBackgroundResource", gpsPillBgRes)
        views.setImageViewResource(R.id.widget_large_gps_dot, gpsDotRes)
        views.setTextViewText(R.id.widget_large_gps_label, gpsLabel)
        views.setTextColor(R.id.widget_large_gps_label, gpsTextColor)
        views.setContentDescription(
            R.id.widget_large_gps_toggle,
            if (snapshot.isRunning) {
                "Status GPS ON Merekam. Ketuk untuk mematikan pelacakan."
            } else {
                "Status GPS OFF. Ketuk untuk menyalakan pelacakan perjalanan."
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
        val mapWidthDp = ((widgetWidthDp - 24) * 0.50).roundToInt().coerceIn(120, 260)
        val mapHeightDp = (widgetHeightDp - 24).coerceIn(104, 220)

        val badgeMeters = when {
            snapshot.displayDistanceMeters >= 50.0 -> snapshot.displayDistanceMeters
            snapshot.totalRouteDistanceMeters >= 50.0 -> snapshot.totalRouteDistanceMeters
            snapshot.totalMeters > 0.0 -> snapshot.totalMeters
            else -> 0.0
        }
        val preferredRoutes = if (snapshot.displayRoute.size >= 2) {
            listOf(snapshot.displayRoute)
        } else {
            snapshot.allRoutes
        }

        val routeBitmap = renderAllRoutesGtaBitmap(
            context = context,
            widthDp = mapWidthDp,
            heightDp = mapHeightDp,
            allRoutes = preferredRoutes,
            badgeDistanceMeters = badgeMeters,
            useMiles = snapshot.useMiles,
            lastLon = snapshot.lastLon,
            lastLat = snapshot.lastLat,
            zoomBias = snapshot.mapZoomBias,
            highContrast = snapshot.highContrast
        )
        views.setImageViewBitmap(R.id.widget_large_map_image, routeBitmap)

        // Tap Kiri -> Dashboard
        val dashboardIntent = buildLaunchPendingIntent(context, 7201, NAV_DASHBOARD)
        views.setOnClickPendingIntent(R.id.widget_large_left_panel, dashboardIntent)
        views.setOnClickPendingIntent(R.id.widget_large_odo_area, dashboardIntent)
        views.setOnClickPendingIntent(R.id.widget_large_maint_area, dashboardIntent)

        // Tap Kanan -> Riwayat (Peta Semua Rute)
        views.setOnClickPendingIntent(
            R.id.widget_large_map_area,
            buildLaunchPendingIntent(context, 7203, NAV_HISTORY)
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
            R.id.widget_large_gps_toggle,
            buildBroadcastPendingIntent(
                context,
                MotoOdoWidgetProvider::class.java,
                ACTION_TOGGLE_TRACKING,
                7204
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

    private fun lonToNormX(lon: Double): Double {
        return ((lon + 180.0) / 360.0).coerceIn(0.0, 1.0)
    }

    private fun latToNormY(lat: Double): Double {
        val clamped = lat.coerceIn(-85.05112878, 85.05112878)
        val rad = Math.toRadians(clamped)
        val sinLat = sin(rad)
        val y = 0.5 - ln((1.0 + sinLat) / (1.0 - sinLat)) / (4.0 * PI)
        return y.coerceIn(0.0, 1.0)
    }

    /**
     * Proyeksi perspektif 3D miring ke depan (GTA VI Tilted Navigation View):
     * - u in [-1..1]: posisi lateral jalan (kiri ke kanan)
     * - v in [0..1]: jarak ke depan dari posisi motor di bawah (v=0) menuju titik tujuan di atas (v=1)
     */
    private fun projectGtaPerspective(
        u: Double,
        v: Double,
        w: Float,
        h: Float
    ): Pair<Float, Float> {
        val depthScale = 1.0 - 0.44 * v
        val clampedV = v.coerceIn(0.0, 1.15)
        val screenY = (h * (0.82 - 0.65 * clampedV.pow(0.86))).toFloat()
        val screenX = (w * 0.50 + (u * w * 0.42 * depthScale)).toFloat()
        return Pair(screenX, screenY)
    }

    /**
     * Memproyeksikan bentuk GEOGRAFIS ASLI rute perjalanan (Web Mercator rotasi rigid isotropik,
     * tanpa distorsi kurva palsu) agar setiap tikungan jalan pada Widget 4x2 persis mengikuti rute di aplikasi
     * dengan skala zoom pas (tidak nyangkut 0,01 km dan tidak terpotong).
     */
    private fun buildNormalizedGtaNavCurve(
        activeRoute: List<Pair<Double, Double>>,
        zoomBias: Int = 0
    ): List<Pair<Double, Double>> {
        if (activeRoute.size >= 2) {
            val sampled = downsampleRoute(activeRoute, 120)
            val mercPts = sampled.map { (lon, lat) ->
                Pair(lonToNormX(lon), latToNormY(lat))
            }

            // Hitung sudut rotasi rigid (heading start -> end mengarah ke atas layar, menjaga rasio 1:1 exact)
            val startP = mercPts.first()
            val endP = mercPts.last()
            val chordDx = endP.first - startP.first
            val chordDy = -(endP.second - startP.second) // +Y = Utara (atas)
            val chordLen = kotlin.math.sqrt(chordDx * chordDx + chordDy * chordDy)
            val rotRad = if (chordLen > 1e-7) {
                // Rotasi sehingga vektor (chordDx, chordDy) mengarah ke (0, +1)
                atan2(chordDx, chordDy)
            } else {
                0.0
            }
            val cosR = cos(rotRad)
            val sinR = sin(rotRad)

            val rotated = ArrayList<Pair<Double, Double>>(mercPts.size)
            var minX = Double.POSITIVE_INFINITY
            var maxX = Double.NEGATIVE_INFINITY
            var minY = Double.POSITIVE_INFINITY
            var maxY = Double.NEGATIVE_INFINITY

            for ((mx, my) in mercPts) {
                val dx = mx - startP.first
                val dy = -(my - startP.second)
                val rx = dx * cosR - dy * sinR
                val ry = dx * sinR + dy * cosR
                if (rx < minX) minX = rx
                if (rx > maxX) maxX = rx
                if (ry < minY) minY = ry
                if (ry > maxY) maxY = ry
                rotated.add(Pair(rx, ry))
            }

            val spanX = maxX - minX
            val spanY = maxY - minY
            val maxSpan = max(spanX, spanY)
            if (maxSpan > 1e-8) {
                val cx = (minX + maxX) * 0.5
                val cy = (minY + maxY) * 0.5
                val zoomMul = 1.28.pow(zoomBias.toDouble()).coerceIn(0.45, 2.8)
                val out = ArrayList<Pair<Double, Double>>(rotated.size)
                for ((rx, ry) in rotated) {
                    val nx = ((rx - cx) / maxSpan) * zoomMul
                    val ny = ((ry - cy) / maxSpan) * zoomMul
                    // Skala isotropik presisi di dalam frame 3D perspektif (margin lega, tidak terpotong)
                    val u = (nx * 1.15).coerceIn(-1.25, 1.25)
                    val v = (0.50 + ny * 0.78).coerceIn(-0.08, 1.06)
                    out.add(Pair(u, v))
                }
                return out
            }
        }

        // Fallback jalan lurus perspektif jika belum ada data rute sama sekali
        val steps = 16
        val fallback = ArrayList<Pair<Double, Double>>(steps + 1)
        for (i in 0..steps) {
            val v = 0.08 + (i.toDouble() / steps.toDouble()) * 0.84
            fallback.add(Pair(0.0, v))
        }
        return fallback
    }

    private fun buildSmoothAndroidPath(pts: List<Pair<Float, Float>>): Path {
        val path = Path()
        if (pts.isEmpty()) return path
        path.moveTo(pts.first().first, pts.first().second)
        if (pts.size == 2) {
            path.lineTo(pts.last().first, pts.last().second)
            return path
        }
        for (i in 0 until pts.size - 1) {
            val curr = pts[i]
            val next = pts[i + 1]
            val midX = (curr.first + next.first) * 0.5f
            val midY = (curr.second + next.second) * 0.5f
            if (i == 0) {
                path.lineTo(midX, midY)
            } else {
                path.quadTo(curr.first, curr.second, midX, midY)
            }
        }
        path.lineTo(pts.last().first, pts.last().second)
        return path
    }

    /**
     * Render Peta Navigasi Jalan GTA VI (Perspektif Miring / Angled 3D GPS Minimap) untuk Widget 4x2:
     * - Sudut pandang miring ke depan (tilted perspective) fokus close-up ke jalan & rute perjalanan terakhir/aktif
     * - Latar peta gelap matte (#181C26) + badan jalan lebar berwarna abu-abu charcoal (#2E3446) dengan garis tepi (#3E465C)
     * - Garis Rute GPS Neon Pink 2-lapis tanpa BlurMaskFilter berat (Layer 1 #4DFF2A9D width 9dp, Layer 2 #FFFF4DB2 width 4dp)
     * - Marker Posisi Motor (Lingkaran hitam #111318 + panah putih ▲) di bagian bawah-tengah
     * - Marker Tujuan (Titik Pink ● #FF4DB2 dengan border #111318) di bagian atas
     * - Indikator Jarak di pojok kiri atas & Kompas N bulat hitam-putih di pojok kanan atas
     */
    fun renderAllRoutesGtaBitmap(
        context: Context,
        widthDp: Int,
        heightDp: Int,
        allRoutes: List<List<Pair<Double, Double>>>,
        badgeDistanceMeters: Double = 0.0,
        useMiles: Boolean = false,
        lastLon: Double? = null,
        lastLat: Double? = null,
        zoomBias: Int = 0,
        highContrast: Boolean = false
    ): Bitmap {
        val density = context.resources.displayMetrics.density.coerceIn(1f, 2.75f)
        val widthPx = (widthDp * density).roundToInt().coerceIn(132, 640)
        val heightPx = (heightDp * density).roundToInt().coerceIn(104, 480)
        val cornerPx = 14f * density
        val w = widthPx.toFloat()
        val h = heightPx.toFloat()

        val bitmap = Bitmap.createBitmap(widthPx, heightPx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)

        val cardRect = RectF(0f, 0f, w, h)
        val clipPath = Path().apply {
            addRoundRect(cardRect, cornerPx, cornerPx, Path.Direction.CW)
        }
        val saveCount = canvas.save()
        canvas.clipPath(clipPath)

        // 1. Latar peta gelap matte (#181C26)
        val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            color = COLOR_GTA_BG
        }
        canvas.drawRect(cardRect, bgPaint)

        // 2. Area Taman (#1B2626) & Air (#121824) sesuai gta_night.json
        val parkArea = Path().apply {
            moveTo(0f, 0f)
            lineTo(w * 0.36f, 0f)
            lineTo(w * 0.24f, h * 0.30f)
            lineTo(0f, h * 0.34f)
            close()
        }
        canvas.drawPath(
            parkArea,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = 0xFF1B2626.toInt()
            }
        )
        val waterArea = Path().apply {
            moveTo(w * 0.76f, 0f)
            lineTo(w, 0f)
            lineTo(w, h * 0.24f)
            lineTo(w * 0.68f, h * 0.16f)
            close()
        }
        canvas.drawPath(
            waterArea,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = 0xFF121824.toInt()
            }
        )

        // 3. Ambil rute perjalanan terakhir yang valid (bukan 0,01 km!) untuk kurva navigasi perspektif GTA VI
        val nonEmptyRoutes = allRoutes.filter { it.size >= 2 }
        val activeNavRoute = nonEmptyRoutes.lastOrNull() ?: emptyList()
        val uvCurve = buildNormalizedGtaNavCurve(activeNavRoute, zoomBias)
        val screenPts = uvCurve.map { uv -> projectGtaPerspective(uv.first, uv.second, w, h) }

        // 4. Gambar simpang / jalan cabang perspektif (Side Streets)
        val mid1 = uvCurve[(uvCurve.size * 0.35).toInt().coerceIn(0, uvCurve.size - 1)]
        val mid2 = uvCurve[(uvCurve.size * 0.72).toInt().coerceIn(0, uvCurve.size - 1)]
        val branches = listOf(
            listOf(
                projectGtaPerspective(mid1.first - 1.35, (mid1.second - 0.08).coerceIn(0.0, 1.0), w, h),
                projectGtaPerspective(mid1.first, mid1.second, w, h),
                projectGtaPerspective(mid1.first + 1.35, (mid1.second + 0.08).coerceIn(0.0, 1.0), w, h)
            ),
            listOf(
                projectGtaPerspective(mid2.first - 1.40, (mid2.second + 0.05).coerceIn(0.0, 1.0), w, h),
                projectGtaPerspective(mid2.first, mid2.second, w, h),
                projectGtaPerspective(mid2.first + 1.30, (mid2.second - 0.06).coerceIn(0.0, 1.0), w, h)
            )
        )
        val sideEdgePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 11.5f * density
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
            color = COLOR_GTA_ROAD_CASING
        }
        val sideBodyPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 8.5f * density
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
            color = COLOR_GTA_ROAD_FILL
        }
        for (branch in branches) {
            val bp = buildSmoothAndroidPath(branch)
            canvas.drawPath(bp, sideEdgePaint)
            canvas.drawPath(bp, sideBodyPaint)
        }

        // 5. Gambar Badan Jalan Utama mengikuti lekuk rute asli (#2E3446 dengan garis tepi #3E465C)
        if (screenPts.size >= 2) {
            val roadPath = buildSmoothAndroidPath(screenPts)
            canvas.drawPath(
                roadPath,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.STROKE
                    strokeWidth = 16.5f * density
                    strokeCap = Paint.Cap.ROUND
                    strokeJoin = Paint.Join.ROUND
                    color = COLOR_GTA_ROAD_CASING
                }
            )
            canvas.drawPath(
                roadPath,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.STROKE
                    strokeWidth = 13.0f * density
                    strokeCap = Paint.Cap.ROUND
                    strokeJoin = Paint.Join.ROUND
                    color = COLOR_GTA_ROAD_FILL
                }
            )

            // 5b. Gambar Blok Gedung 3D (fill-extrusion #222736, opacity 0.85) di sekitar koridor rute
            val bldgWallPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = 0xD9222736.toInt()
            }
            val bldgRoofPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = 0xE6293042.toInt()
            }
            val bldgEdgePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 0.8f * density
                color = 0x553E465C
            }
            val buildingSpecs = listOf(
                doubleArrayOf(-1.12, -0.64, 0.08, 0.28, 9.0),
                doubleArrayOf(-1.14, -0.68, 0.50, 0.70, 7.5),
                doubleArrayOf(0.64, 1.12, 0.12, 0.34, 9.5),
                doubleArrayOf(0.66, 1.14, 0.52, 0.74, 8.0)
            )
            for (spec in buildingSpecs) {
                val u0 = spec[0]
                val u1 = spec[1]
                val v0 = spec[2]
                val v1 = spec[3]
                val hPx = (spec[4] * density).toFloat()

                val basePts = listOf(
                    projectGtaPerspective(u0, v0, w, h),
                    projectGtaPerspective(u1, v0, w, h),
                    projectGtaPerspective(u1, v1, w, h),
                    projectGtaPerspective(u0, v1, w, h)
                )
                val roofPts = basePts.map { Pair(it.first, it.second - hPx) }

                val wallPath = Path().apply {
                    moveTo(basePts[0].first, basePts[0].second)
                    lineTo(basePts[1].first, basePts[1].second)
                    lineTo(basePts[2].first, basePts[2].second)
                    lineTo(roofPts[2].first, roofPts[2].second)
                    lineTo(roofPts[1].first, roofPts[1].second)
                    lineTo(roofPts[0].first, roofPts[0].second)
                    close()
                }
                canvas.drawPath(wallPath, bldgWallPaint)

                val roofPath = Path().apply {
                    moveTo(roofPts[0].first, roofPts[0].second)
                    lineTo(roofPts[1].first, roofPts[1].second)
                    lineTo(roofPts[2].first, roofPts[2].second)
                    lineTo(roofPts[3].first, roofPts[3].second)
                    close()
                }
                canvas.drawPath(roofPath, bldgRoofPaint)
                canvas.drawPath(roofPath, bldgEdgePaint)
            }
        }

        // 6. Gambar Garis Rute GPS Neon Pink (Layer glow bawah #FF2A9D 0.35 width 10.0 + Layer inti #FF66B8 width 4.5)
        if (screenPts.size >= 2) {
            val routePath = buildSmoothAndroidPath(screenPts)

            // Layer glow bawah: lineColor "#FF2A9D", lineOpacity 0.35, lineWidth 10.0dp
            canvas.drawPath(
                routePath,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.STROKE
                    strokeWidth = 10.0f * density
                    strokeCap = Paint.Cap.ROUND
                    strokeJoin = Paint.Join.ROUND
                    color = 0x59FF2A9D
                }
            )

            // Layer inti atas: lineColor "#FF66B8", lineWidth 4.5dp
            canvas.drawPath(
                routePath,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.STROKE
                    strokeWidth = 4.5f * density
                    strokeCap = Paint.Cap.ROUND
                    strokeJoin = Paint.Join.ROUND
                    color = 0xFFFF66B8.toInt()
                }
            )

            // 7. Marker Tujuan / Ujung Rute (Atas): Lingkaran pink solid (#FF4DB2) dengan border gelap (#111318)
            val (ex, ey) = screenPts.last()
            canvas.drawCircle(
                ex,
                ey,
                8.5f * density,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.FILL
                    color = COLOR_PINK_OUTER
                }
            )
            canvas.drawCircle(
                ex,
                ey,
                5.8f * density,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.FILL
                    color = COLOR_START_DARK
                }
            )
            canvas.drawCircle(
                ex,
                ey,
                4.4f * density,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.FILL
                    color = COLOR_PINK_CORE
                }
            )

            // 8. Marker Posisi Motor (Bawah-Tengah): Lingkaran hitam pekat (#111318) + ring tipis + panah putih (▲)
            val (sx, sy) = screenPts.first()
            var angleRad = (-PI / 2.0).toFloat()
            for (i in 1 until screenPts.size) {
                val dx = screenPts[i].first - sx
                val dy = screenPts[i].second - sy
                if (dx * dx + dy * dy >= 18f) {
                    angleRad = atan2(dy.toDouble(), dx.toDouble()).toFloat()
                    break
                }
            }

            val startRadius = 10.2f * density
            canvas.drawCircle(
                sx,
                sy + 1.4f * density,
                startRadius + 1.0f * density,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.FILL
                    color = 0x66000000
                }
            )
            canvas.drawCircle(
                sx,
                sy,
                startRadius,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.FILL
                    color = COLOR_START_DARK
                }
            )
            canvas.drawCircle(
                sx,
                sy,
                startRadius,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.STROKE
                    strokeWidth = 1.5f * density
                    color = 0xD9F1F5F4.toInt()
                }
            )

            val arrowSave = canvas.save()
            canvas.translate(sx, sy)
            canvas.rotate(Math.toDegrees(angleRad.toDouble()).toFloat() + 90f)
            val s = startRadius * 0.56f
            val arrowPath = Path().apply {
                moveTo(0f, -s * 1.06f)
                lineTo(s * 0.86f, s * 0.86f)
                lineTo(0f, s * 0.34f)
                lineTo(-s * 0.86f, s * 0.86f)
                close()
            }
            canvas.drawPath(
                arrowPath,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.FILL
                    color = 0xFFFFFFFF.toInt()
                }
            )
            canvas.restoreToCount(arrowSave)
        }

        // 9. Indikator Jarak Asli di Pojok Kiri Atas (hanya bila jarak valid > 0, bukan angka palsu)
        if (badgeDistanceMeters > 0.0) {
            val distText = formatDistanceBadge(badgeDistanceMeters, useMiles)
            val distTextPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = COLOR_TEXT
                textSize = 10.0f * density
                isFakeBoldText = true
            }
            val dtw = distTextPaint.measureText(distText)
            val dRect = RectF(
                7f * density,
                7f * density,
                7f * density + dtw + 13f * density,
                7f * density + 19f * density
            )
            canvas.drawRoundRect(
                dRect,
                8f * density,
                8f * density,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.FILL
                    color = 0xD9111318.toInt()
                }
            )
            canvas.drawRoundRect(
                dRect,
                8f * density,
                8f * density,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.STROKE
                    strokeWidth = 0.8f * density
                    color = 0x2EF1F5F4
                }
            )
            canvas.drawText(
                distText,
                dRect.left + 6.5f * density,
                dRect.bottom - 5.4f * density,
                distTextPaint
            )
        }

        // 10. Badge Kompas N Bulat Hitam-Putih di Pojok Kanan Atas
        val compRadius = 10.5f * density
        val compCx = widthPx - compRadius - 7f * density
        val compCy = compRadius + 7f * density
        canvas.drawCircle(
            compCx,
            compCy,
            compRadius,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = COLOR_START_DARK
            }
        )
        canvas.drawCircle(
            compCx,
            compCy,
            compRadius,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 1.1f * density
                color = 0x52F1F5F4
            }
        )
        val nPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFFFFFFFF.toInt()
            textSize = 9.5f * density
            isFakeBoldText = true
            textAlign = Paint.Align.CENTER
        }
        canvas.drawText("N", compCx, compCy + 3.4f * density, nPaint)

        canvas.restoreToCount(saveCount)

        val strokeW = max(1f, 1f * density)
        val half = strokeW / 2f
        val borderRect = RectF(half, half, widthPx - half, heightPx - half)
        val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = strokeW
            color = if (highContrast) COLOR_BORDER_HC else COLOR_BORDER
        }
        canvas.drawRoundRect(borderRect, cornerPx, cornerPx, borderPaint)

        return bitmap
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
