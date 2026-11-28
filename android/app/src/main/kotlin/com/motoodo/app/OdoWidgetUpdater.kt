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
import android.graphics.BitmapFactory
import android.graphics.BlurMaskFilter
import android.graphics.Canvas
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Rect
import android.graphics.RectF
import android.net.Uri
import android.os.Bundle
import android.util.LruCache
import android.view.View
import android.widget.RemoteViews
import androidx.core.content.ContextCompat
import com.google.android.gms.location.LocationServices
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.Locale
import java.util.concurrent.Executors
import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.floor
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min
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

data class WidgetRouteSelection(
    val tripId: String?,
    val distanceMeters: Double,
    val points: List<Pair<Double, Double>>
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
    val routePoints: List<Pair<Double, Double>>,
    val routeDistanceMeters: Double,
    val displayedTripId: String?,
    val lastLon: Double?,
    val lastLat: Double?,
    val mapZoomBias: Int
)

object OdoWidgetUpdater {
    const val PREFS_NAME = "odo"
    const val ACTION_TOGGLE_TRACKING = "com.motoodo.app.ACTION_WIDGET_TOGGLE_TRACKING"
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

    private val COLOR_ACTIVE = 0xFF49CDA5.toInt()
    private val COLOR_NAVY_BG = 0xFF101622.toInt()
    private val COLOR_NAVY_GRID = 0xFF1E293D.toInt()
    private val COLOR_PINK_OUTER = 0x55FF1E90.toInt()
    private val COLOR_PINK_MID = 0xAAFF3FA4.toInt()
    private val COLOR_PINK_CORE = 0xFFFF75C3.toInt()
    private val COLOR_PINK_DOT = 0xFFFF4FA8.toInt()
    private val COLOR_START_DARK = 0xFF0A0E14.toInt()
    private val COLOR_TEXT = 0xFFF1F5F4.toInt()
    private val COLOR_SECONDARY = 0xFFB2C2BE.toInt()
    private val COLOR_MUTED = 0xFF708781.toInt()
    private val COLOR_WARNING = 0xFFE6A23C.toInt()
    private val COLOR_DANGER = 0xFFEF5350.toInt()
    private const val COLOR_BORDER = 0x1AF1F5F4
    private const val COLOR_BORDER_HC = 0x3DF1F5F4

    private val tileExecutor = Executors.newSingleThreadExecutor()
    private val memoryTileCache = LruCache<String, Bitmap>(48)

    // Matriks warna Dark-Mode Navy/Slate Matte (#101622) untuk ubin OpenStreetMap tanpa API key
    private val obsidianTileColorFilter = ColorMatrixColorFilter(
        ColorMatrix(
            floatArrayOf(
                -0.2000f, -0.6800f, -0.0700f, 0.0f, 212.0f,
                -0.2150f, -0.7100f, -0.0750f, 0.0f, 224.0f,
                -0.2350f, -0.7500f, -0.0850f, 0.0f, 244.0f,
                 0.0000f,  0.0000f,  0.0000f, 1.0f,   0.0f
            )
        )
    )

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
                buildLargeRemoteViews(appContext, initialSnapshot, options, allowNetworkFetch = false)
            )
        }

        ensureLastKnownLocationThenRefresh(appContext) {
            tileExecutor.execute {
                try {
                    val freshSnapshot = readSnapshot(appContext)
                    for (widgetId in appWidgetIds) {
                        val options = manager.getAppWidgetOptions(widgetId)
                        val views = buildLargeRemoteViews(
                            appContext,
                            freshSnapshot,
                            options,
                            allowNetworkFetch = true
                        )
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
                .putBoolean("autoTracking", false)
                .putBoolean("widgetChangedAutoTracking", true)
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
                    "speed" to 0.0,
                    "autoTracking" to false
                )
            )
            updateAllWidgets(appContext, pendingResult)
        } else {
            if (!hasPerm) {
                pendingResult?.finish()
                launchActivityTarget(appContext, NAV_START_TRACKING)
                return
            }
            prefs.edit()
                .putBoolean("autoTracking", true)
                .putBoolean("widgetChangedAutoTracking", true)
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
                        "paused" to false,
                        "autoTracking" to true
                    )
                )
            } catch (_: Exception) {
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
        val routeSelection = resolveBestRouteSelection(prefs, isRunning)
        val routePoints = routeSelection.points

        val lastLon: Double? = if (prefs.contains("lastLon")) {
            prefs.getFloat("lastLon", 106.82715f).toDouble().takeIf { it.isFinite() }
        } else {
            routePoints.lastOrNull()?.first
        }
        val lastLat: Double? = if (prefs.contains("lastLat")) {
            prefs.getFloat("lastLat", -6.17539f).toDouble().takeIf { it.isFinite() }
        } else {
            routePoints.lastOrNull()?.second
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
            routePoints = routePoints,
            routeDistanceMeters = routeSelection.distanceMeters,
            displayedTripId = routeSelection.tripId,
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

    /**
     * Aturan rasio sisa km perawatan:
     * remainingKm = intervalKm - (totalKm - lastServiceKm)
     * remainingRatio = remainingKm / intervalKm
     * - Hijau (SAFE): > 30%
     * - Amber (DUE_SOON): 10% - 30% (termasuk batasnya)
     * - Merah (OVERDUE): < 10% atau lewat interval
     */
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

    private fun resolveBestRouteSelection(
        prefs: android.content.SharedPreferences,
        isRunning: Boolean
    ): WidgetRouteSelection {
        if (isRunning) {
            val activePts = parseRouteCoordinates(prefs.getString("activeRoute", null))
            val activeDist = prefs.getFloat("activeDistance", 0f).toDouble().coerceAtLeast(0.0)
            if (activePts.isNotEmpty()) {
                return WidgetRouteSelection(
                    tripId = null,
                    distanceMeters = activeDist,
                    points = activePts
                )
            }
        }
        val rawHistory = prefs.getString("history", null)
        if (!rawHistory.isNullOrBlank()) {
            try {
                val arr = JSONArray(rawHistory)
                for (i in arr.length() - 1 downTo 0) {
                    val tripObj = arr.optJSONObject(i) ?: continue
                    val routeArr = tripObj.optJSONArray("route") ?: continue
                    val pts = parseRouteArray(routeArr)
                    if (pts.isNotEmpty()) {
                        val id = tripObj.optString("id", "").takeIf { it.isNotEmpty() }
                        val dist = tripObj.optDouble("distance", 0.0).coerceAtLeast(0.0)
                        return WidgetRouteSelection(
                            tripId = id,
                            distanceMeters = dist,
                            points = pts
                        )
                    }
                }
            } catch (_: Exception) {
            }
        }
        return WidgetRouteSelection(
            tripId = null,
            distanceMeters = 0.0,
            points = emptyList()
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
        val formatted = String.format(Locale.US, "%.2f", safe)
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
        options: Bundle?,
        allowNetworkFetch: Boolean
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

        val gpsReady = snapshot.isRunning ||
            (snapshot.autoTracking && snapshot.hasLocationPermission)
        val gpsDotRes: Int
        val gpsLabel: String
        val gpsTextColor: Int
        when {
            snapshot.isRunning && snapshot.isPaused -> {
                gpsDotRes = R.drawable.odo_widget_dot_warning
                gpsLabel = "Jeda"
                gpsTextColor = COLOR_WARNING
            }
            snapshot.isRunning -> {
                gpsDotRes = R.drawable.odo_widget_dot_active
                gpsLabel = "GPS"
                gpsTextColor = COLOR_SECONDARY
            }
            gpsReady -> {
                gpsDotRes = R.drawable.odo_widget_dot_active
                gpsLabel = "GPS"
                gpsTextColor = COLOR_SECONDARY
            }
            else -> {
                gpsDotRes = R.drawable.odo_widget_dot_muted
                gpsLabel = "Off"
                gpsTextColor = COLOR_MUTED
            }
        }
        views.setImageViewResource(R.id.widget_large_gps_dot, gpsDotRes)
        views.setTextViewText(R.id.widget_large_gps_label, gpsLabel)
        views.setTextColor(R.id.widget_large_gps_label, gpsTextColor)
        views.setContentDescription(
            R.id.widget_large_gps_toggle,
            if (gpsReady) {
                "Status GPS aktif. Ketuk untuk menghentikan pelacakan."
            } else {
                "Status GPS nonaktif. Ketuk untuk mulai melacak perjalanan."
            }
        )

        // Tepat TIGA ikon perawatan di Widget 4x2: Oli | Rem | Servis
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
        val routeBitmap = renderRouteBitmap(
            context = context,
            widthDp = mapWidthDp,
            heightDp = mapHeightDp,
            routePoints = snapshot.routePoints,
            routeDistanceMeters = snapshot.routeDistanceMeters,
            useMiles = snapshot.useMiles,
            lastLon = snapshot.lastLon,
            lastLat = snapshot.lastLat,
            zoomBias = snapshot.mapZoomBias,
            highContrast = snapshot.highContrast,
            allowNetworkFetch = allowNetworkFetch
        )
        views.setImageViewBitmap(R.id.widget_large_map_image, routeBitmap)

        // Tap Kiri -> Dashboard
        val dashboardIntent = buildLaunchPendingIntent(context, 7201, NAV_DASHBOARD)
        views.setOnClickPendingIntent(R.id.widget_large_left_panel, dashboardIntent)
        views.setOnClickPendingIntent(R.id.widget_large_odo_area, dashboardIntent)
        views.setOnClickPendingIntent(R.id.widget_large_maint_area, dashboardIntent)

        // Tap Kanan -> Detail Trip yang ditampilkan atau Riwayat
        val rightNavTarget = if (!snapshot.displayedTripId.isNullOrBlank()) {
            "trip:${snapshot.displayedTripId}"
        } else if (snapshot.routePoints.isNotEmpty()) {
            NAV_LATEST_TRIP
        } else {
            NAV_HISTORY
        }
        views.setOnClickPendingIntent(
            R.id.widget_large_map_area,
            buildLaunchPendingIntent(context, 7203, rightNavTarget)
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

    private data class WidgetMapCamera(
        val centerNormX: Double,
        val centerNormY: Double,
        val zoom: Int
    )

    private fun resolveWidgetCamera(
        routePoints: List<Pair<Double, Double>>,
        lastLon: Double?,
        lastLat: Double?,
        widthPx: Int,
        heightPx: Int,
        density: Float,
        zoomBias: Int
    ): WidgetMapCamera {
        val validPts = ArrayList<Pair<Double, Double>>(routePoints.size + 1)
        validPts.addAll(routePoints)
        if (validPts.isEmpty() && lastLon != null && lastLat != null) {
            validPts.add(Pair(lastLon, lastLat))
        }

        if (validPts.isEmpty()) {
            val baseZoom = (14 + zoomBias).coerceIn(4, 18)
            return WidgetMapCamera(
                centerNormX = lonToNormX(106.827153),
                centerNormY = latToNormY(-6.175392),
                zoom = baseZoom
            )
        }

        if (validPts.size == 1) {
            val (lon, lat) = validPts.first()
            val baseZoom = (15 + zoomBias).coerceIn(4, 18)
            return WidgetMapCamera(
                centerNormX = lonToNormX(lon),
                centerNormY = latToNormY(lat),
                zoom = baseZoom
            )
        }

        var minX = 1.0
        var maxX = 0.0
        var minY = 1.0
        var maxY = 0.0
        for ((lon, lat) in validPts) {
            val nx = lonToNormX(lon)
            val ny = latToNormY(lat)
            if (nx < minX) minX = nx
            if (nx > maxX) maxX = nx
            if (ny < minY) minY = ny
            if (ny > maxY) maxY = ny
        }

        val padSide = 16.0 * density
        val padTop = 20.0 * density
        val padBottom = 26.0 * density
        val availW = max(32.0, widthPx - padSide * 2.0)
        val availH = max(32.0, heightPx - padTop - padBottom)
        val spanX = max(maxX - minX, 1e-6)
        val spanY = max(maxY - minY, 1e-6)
        val targetWorld = min(availW / spanX, availH / spanY)
        val fittedZoom = floor(ln(targetWorld / 256.0) / ln(2.0)).toInt().coerceIn(10, 16)
        val finalZoom = (fittedZoom + zoomBias).coerceIn(4, 18)

        val centerNormX = if (zoomBias > 0) {
            lonToNormX(validPts.last().first)
        } else {
            (minX + maxX) / 2.0
        }
        val centerNormY = if (zoomBias > 0) {
            latToNormY(validPts.last().second)
        } else {
            (minY + maxY) / 2.0
        }

        return WidgetMapCamera(
            centerNormX = centerNormX,
            centerNormY = centerNormY,
            zoom = finalZoom
        )
    }

    private fun loadOrFetchDarkTile(
        context: Context,
        z: Int,
        x: Int,
        y: Int,
        allowNetworkFetch: Boolean
    ): Bitmap? {
        val key = "$z/$x/$y"
        memoryTileCache.get(key)?.let { return it }

        val cacheDir = File(context.cacheDir, "odo_dark_tiles")
        if (!cacheDir.exists()) {
            cacheDir.mkdirs()
        }
        val diskFile = File(cacheDir, "osm_dark_${z}_${x}_${y}.png")
        if (diskFile.exists() && diskFile.length() > 64L) {
            val ageMs = System.currentTimeMillis() - diskFile.lastModified()
            if (ageMs < 21L * 24L * 3600L * 1000L) {
                BitmapFactory.decodeFile(diskFile.absolutePath)?.let { bmp ->
                    memoryTileCache.put(key, bmp)
                    return bmp
                }
            }
        }

        if (!allowNetworkFetch) return null

        var conn: HttpURLConnection? = null
        return try {
            val url = URL("https://tile.openstreetmap.org/$z/$x/$y.png")
            conn = (url.openConnection() as HttpURLConnection).apply {
                connectTimeout = 3500
                readTimeout = 4000
                instanceFollowRedirects = true
                setRequestProperty(
                    "User-Agent",
                    "MOTO-ODO/2.2 (${context.packageName}; Android Motorcycle Telemetry)"
                )
            }
            if (conn.responseCode == HttpURLConnection.HTTP_OK) {
                val bytes = conn.inputStream.use { it.readBytes() }
                if (bytes.isNotEmpty()) {
                    try {
                        diskFile.writeBytes(bytes)
                    } catch (_: Exception) {
                    }
                    BitmapFactory.decodeByteArray(bytes, 0, bytes.size)?.also { bmp ->
                        memoryTileCache.put(key, bmp)
                    }
                } else {
                    null
                }
            } else {
                null
            }
        } catch (_: Exception) {
            null
        } finally {
            conn?.disconnect()
        }
    }

    fun renderRouteBitmap(
        context: Context,
        widthDp: Int,
        heightDp: Int,
        routePoints: List<Pair<Double, Double>>,
        routeDistanceMeters: Double = 0.0,
        useMiles: Boolean = false,
        lastLon: Double? = null,
        lastLat: Double? = null,
        zoomBias: Int = 0,
        highContrast: Boolean = false,
        allowNetworkFetch: Boolean = false
    ): Bitmap {
        val density = context.resources.displayMetrics.density.coerceIn(1f, 2.75f)
        val widthPx = (widthDp * density).roundToInt().coerceIn(132, 640)
        val heightPx = (heightDp * density).roundToInt().coerceIn(104, 480)
        val cornerPx = 14f * density

        val bitmap = Bitmap.createBitmap(widthPx, heightPx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)

        val cardRect = RectF(0f, 0f, widthPx.toFloat(), heightPx.toFloat())
        val clipPath = Path().apply {
            addRoundRect(cardRect, cornerPx, cornerPx, Path.Direction.CW)
        }
        val saveCount = canvas.save()
        canvas.clipPath(clipPath)

        // Latar Navy/Slate Matte (#101622)
        val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            color = COLOR_NAVY_BG
        }
        canvas.drawRect(cardRect, bgPaint)

        val camera = resolveWidgetCamera(
            routePoints = routePoints,
            lastLon = lastLon,
            lastLat = lastLat,
            widthPx = widthPx,
            heightPx = heightPx,
            density = density,
            zoomBias = zoomBias
        )

        // 1. Gambar Slippy Dark Map Tiles (OpenStreetMap + Dark-Mode Navy LUT)
        val z = camera.zoom
        val maxTiles = 1 shl z
        val worldPx = 256.0 * maxTiles
        val centerWorldX = camera.centerNormX * worldPx
        val centerWorldY = camera.centerNormY * worldPx
        val minTileX = floor((centerWorldX - widthPx / 2.0) / 256.0).toInt()
        val maxTileX = floor((centerWorldX + widthPx / 2.0) / 256.0).toInt()
        val minTileY = floor((centerWorldY - heightPx / 2.0) / 256.0).toInt()
            .coerceIn(0, maxTiles - 1)
        val maxTileY = floor((centerWorldY + heightPx / 2.0) / 256.0).toInt()
            .coerceIn(0, maxTiles - 1)

        val tilePaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply {
            colorFilter = obsidianTileColorFilter
        }

        var allTilesDrawn = true
        for (ty in minTileY..maxTileY) {
            for (tx in minTileX..maxTileX) {
                val wrappedX = ((tx % maxTiles) + maxTiles) % maxTiles
                val tileBmp = loadOrFetchDarkTile(
                    context = context,
                    z = z,
                    x = wrappedX,
                    y = ty,
                    allowNetworkFetch = allowNetworkFetch
                )
                val left = (widthPx / 2.0 + (tx * 256.0 - centerWorldX)).toFloat()
                val top = (heightPx / 2.0 + (ty * 256.0 - centerWorldY)).toFloat()
                val dstRect = RectF(left, top, left + 256.4f, top + 256.4f)
                if (tileBmp != null) {
                    val srcRect = Rect(0, 0, tileBmp.width, tileBmp.height)
                    canvas.drawBitmap(tileBmp, srcRect, dstRect, tilePaint)
                } else {
                    allTilesDrawn = false
                }
            }
        }

        // 2. Jika offline / ubin belum terunduh semua, gambar grid navy halus
        if (!allTilesDrawn) {
            val gridPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = max(1f, 0.9f * density)
                color = COLOR_NAVY_GRID
                alpha = 190
            }
            val stepPx = 28f * density
            var x = stepPx
            while (x < widthPx) {
                canvas.drawLine(x, 0f, x, heightPx.toFloat(), gridPaint)
                x += stepPx
            }
            var y = stepPx
            while (y < heightPx) {
                canvas.drawLine(0f, y, widthPx.toFloat(), y, gridPaint)
                y += stepPx
            }
        }

        // 3. Proyeksikan titik rute asli ke layar (jangan pernah menggambar rute palsu jika kosong)
        val sampled = downsampleRoute(routePoints, 180)
        val screenPts = ArrayList<Pair<Float, Float>>(sampled.size + 1)
        for ((lon, lat) in sampled) {
            val sx = (widthPx / 2.0 + (lonToNormX(lon) * worldPx - centerWorldX)).toFloat()
            val sy = (heightPx / 2.0 + (latToNormY(lat) * worldPx - centerWorldY)).toFloat()
            screenPts.add(Pair(sx, sy))
        }

        if (screenPts.size >= 2) {
            val routePath = Path().apply {
                moveTo(screenPts[0].first, screenPts[0].second)
                for (i in 1 until screenPts.size) {
                    lineTo(screenPts[i].first, screenPts[i].second)
                }
            }

            // 1. Outer Glow Pink (#55FF1E90)
            val outerGlowPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 6.4f * density
                strokeCap = Paint.Cap.ROUND
                strokeJoin = Paint.Join.ROUND
                color = COLOR_PINK_OUTER
                maskFilter = BlurMaskFilter(3.0f * density, BlurMaskFilter.Blur.NORMAL)
            }
            canvas.drawPath(routePath, outerGlowPaint)

            // 2. Middle Pink (#AAFF3FA4)
            val middlePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 3.8f * density
                strokeCap = Paint.Cap.ROUND
                strokeJoin = Paint.Join.ROUND
                color = COLOR_PINK_MID
            }
            canvas.drawPath(routePath, middlePaint)

            // 3. Core Pink (#FFFF75C3)
            val corePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 2.4f * density
                strokeCap = Paint.Cap.ROUND
                strokeJoin = Paint.Join.ROUND
                color = COLOR_PINK_CORE
            }
            canvas.drawPath(routePath, corePaint)
        }

        // 4. Marker Akhir (Titik Pink) & Marker Awal (Panah Putih dalam Lingkaran Hitam)
        if (screenPts.isNotEmpty()) {
            val (sx, sy) = screenPts.first()
            val (ex, ey) = screenPts.last()

            if (screenPts.size >= 2) {
                // Titik Pink Akhir Perjalanan
                val endGlow = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.FILL
                    color = COLOR_PINK_OUTER
                }
                val endOutline = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.FILL
                    color = COLOR_START_DARK
                }
                val endCore = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.FILL
                    color = COLOR_PINK_DOT
                }
                canvas.drawCircle(ex, ey, 8.2f * density, endGlow)
                canvas.drawCircle(ex, ey, 5.4f * density, endOutline)
                canvas.drawCircle(ex, ey, 4.1f * density, endCore)
            }

            // Hitung sudut arah segmen awal untuk Panah Awal Perjalanan
            var angleRad = (-PI / 4.0).toFloat()
            for (i in 1 until screenPts.size) {
                val dx = screenPts[i].first - sx
                val dy = screenPts[i].second - sy
                if (dx * dx + dy * dy >= 16f) {
                    angleRad = atan2(dy.toDouble(), dx.toDouble()).toFloat()
                    break
                }
            }

            val startRadius = 6.8f * density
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
                    strokeWidth = 1.4f * density
                    color = COLOR_TEXT
                }
            )

            val arrowSave = canvas.save()
            canvas.translate(sx, sy)
            canvas.rotate(Math.toDegrees(angleRad.toDouble()).toFloat() + 90f)
            val s = startRadius * 0.56f
            val arrowPath = Path().apply {
                moveTo(0f, -s * 1.05f)
                lineTo(s * 0.85f, s * 0.88f)
                lineTo(0f, s * 0.36f)
                lineTo(-s * 0.85f, s * 0.88f)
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
        } else {
            // Belum ada rute: Tampilkan pill "Siap Berkendara"
            val readyText = "Siap Berkendara"
            val readyPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = COLOR_TEXT
                textSize = 10f * density
                isFakeBoldText = true
            }
            val tw = readyPaint.measureText(readyText)
            val pillW = tw + 16f * density
            val pillH = 20f * density
            val pillRect = RectF(
                (widthPx - pillW) / 2f,
                (heightPx - pillH) / 2f,
                (widthPx + pillW) / 2f,
                (heightPx + pillH) / 2f
            )
            canvas.drawRoundRect(
                pillRect,
                pillH / 2f,
                pillH / 2f,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.FILL
                    color = 0xD9101622.toInt()
                }
            )
            canvas.drawText(
                readyText,
                pillRect.left + 8f * density,
                pillRect.bottom - 6f * density,
                readyPaint
            )
        }

        // 5. Kompas N kecil di kanan atas
        val compW = 20f * density
        val compH = 23f * density
        val compLeft = widthPx - compW - 6f * density
        val compTop = 6f * density
        val compRect = RectF(compLeft, compTop, compLeft + compW, compTop + compH)
        canvas.drawRoundRect(
            compRect,
            6f * density,
            6f * density,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = 0xD9101622.toInt()
            }
        )
        val nPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = COLOR_TEXT
            textSize = 8.2f * density
            isFakeBoldText = true
            textAlign = Paint.Align.CENTER
        }
        canvas.drawText("N", compRect.centerX(), compRect.top + 9.2f * density, nPaint)
        val triPath = Path().apply {
            val cx = compRect.centerX()
            val topY = compRect.top + 11.2f * density
            val botY = compRect.bottom - 3.5f * density
            moveTo(cx, topY)
            lineTo(cx + 3.4f * density, botY)
            lineTo(cx, botY - 1.6f * density)
            lineTo(cx - 3.4f * density, botY)
            close()
        }
        canvas.drawPath(
            triPath,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = COLOR_TEXT
            }
        )

        // 6. Badge Jarak di kanan bawah (jika ada rute)
        if (screenPts.isNotEmpty() && routeDistanceMeters > 0.0) {
            val distText = formatDistanceBadge(routeDistanceMeters, useMiles)
            val distTextPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = COLOR_TEXT
                textSize = 9.5f * density
                isFakeBoldText = true
            }
            val dtw = distTextPaint.measureText(distText)
            val dRect = RectF(
                widthPx - dtw - 16f * density,
                heightPx - 22f * density,
                widthPx - 6f * density,
                heightPx - 5f * density
            )
            canvas.drawRoundRect(
                dRect,
                8.5f * density,
                8.5f * density,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.FILL
                    color = 0xE0101622.toInt()
                }
            )
            canvas.drawText(
                distText,
                dRect.left + 5f * density,
                dRect.bottom - 4.8f * density,
                distTextPaint
            )
        }

        // 7. Label "Rute Offline" atau "© OSM" di kiri atas
        val topBadgeText = if (allTilesDrawn) "© OSM" else "Rute Offline"
        val topBadgePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = COLOR_SECONDARY
            textSize = 8.2f * density
        }
        val tbW = topBadgePaint.measureText(topBadgeText)
        val tbRect = RectF(
            6f * density,
            6f * density,
            6f * density + tbW + 9f * density,
            6f * density + 14.5f * density
        )
        canvas.drawRoundRect(
            tbRect,
            5f * density,
            5f * density,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = 0xBF101622.toInt()
            }
        )
        canvas.drawText(
            topBadgeText,
            tbRect.left + 4.5f * density,
            tbRect.bottom - 3.8f * density,
            topBadgePaint
        )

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
