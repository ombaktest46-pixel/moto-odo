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
import android.graphics.BlurMaskFilter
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
    val allRoutes: List<List<Pair<Double, Double>>>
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

    // Palet Vector Map HD Gaya GTA VI Night (Zero Raster Noise / Bebas Burik)
    private val COLOR_ACTIVE = 0xFF49CDA5.toInt()
    private val COLOR_GTA_BG = 0xFF1A1E29.toInt()
    private val COLOR_GTA_WATER = 0xFF11151E.toInt()
    private val COLOR_GTA_PARK = 0xFF1F2633.toInt()
    private val COLOR_GTA_ROAD_CASING = 0xFF252B38.toInt()
    private val COLOR_GTA_ROAD_FILL = 0xFF32394A.toInt()
    private val COLOR_GTA_BLDG_WALL = 0xD9262C3A.toInt()
    private val COLOR_GTA_BLDG_ROOF = 0xE62C3344.toInt()

    // Garis Rute Neon Pink Menyala (GTA VI GPS Line)
    private val COLOR_PINK_OUTER = 0x59FF1E90.toInt() // #FF1E90 opacity 0.35
    private val COLOR_PINK_MID = 0xB8FF2A9D.toInt()
    private val COLOR_PINK_CORE = 0xFFFF52B4.toInt()  // #FF52B4 opacity 1.0
    private val COLOR_PINK_PULSE_DOT = 0xFFFF85C8.toInt()
    private val COLOR_START_DARK = 0xFF0A0E14.toInt()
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
     * Mengambil SEMUA titik rute dari seluruh riwayat perjalanan (allTrips) + rute aktif jika sedang berjalan,
     * bukan cuma 1 trip terakhir!
     */
    private fun resolveAllRoutesSelection(
        prefs: android.content.SharedPreferences,
        isRunning: Boolean
    ): WidgetAllRoutesSelection {
        val routes = ArrayList<List<Pair<Double, Double>>>()
        var totalDist = 0.0
        var latestTripId: String? = null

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
                    }
                }
            } catch (_: Exception) {
            }
        }

        if (isRunning) {
            val activePts = parseRouteCoordinates(prefs.getString("activeRoute", null))
            val activeDist = prefs.getFloat("activeDistance", 0f).toDouble().coerceAtLeast(0.0)
            totalDist += activeDist
            if (activePts.isNotEmpty()) {
                routes.add(activePts)
            }
        }

        return WidgetAllRoutesSelection(
            latestTripId = latestTripId,
            totalDistanceMeters = totalDist,
            allRoutes = routes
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

        val badgeMeters = if (snapshot.totalRouteDistanceMeters > 0.0) {
            snapshot.totalRouteDistanceMeters
        } else {
            snapshot.totalMeters
        }

        val routeBitmap = renderAllRoutesGtaBitmap(
            context = context,
            widthDp = mapWidthDp,
            heightDp = mapHeightDp,
            allRoutes = snapshot.allRoutes,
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
     * Render Mini-Map Vector HD Gaya GTA VI untuk Widget 4x2:
     * - Auto-Zoom & Fit Bounds dengan padding 15% membungkus SEMUA titik rute dari seluruh perjalanan (allRoutes)
     * - Latar vector matte bersih (#1A1E29) tanpa teks nama desa burik
     * - Seluruh jaringan garis rute Neon Pink Glow (#FF1E90 + #FF2A9D + #FF52B4)
     * - Titik-titik riwayat perjalanan (#FF85C8 ber-outline putih tipis) + 1 panah awal & 1 titik pink akhir
     * - Badge jarak di pojok kiri atas & badge kompas N bulat hitam-putih di pojok kanan atas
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

        val bitmap = Bitmap.createBitmap(widthPx, heightPx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)

        val cardRect = RectF(0f, 0f, widthPx.toFloat(), heightPx.toFloat())
        val clipPath = Path().apply {
            addRoundRect(cardRect, cornerPx, cornerPx, Path.Direction.CW)
        }
        val saveCount = canvas.save()
        canvas.clipPath(clipPath)

        // 1. Background / Land Matte Dark Slate Bersih (#1A1E29) — 100% bebas burik!
        val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            color = COLOR_GTA_BG
        }
        canvas.drawRect(cardRect, bgPaint)

        // 2. Gambar blok-blok jalan & ekstrusi gedung 3D halus khas minimap GTA VI (tanpa label teks!)
        drawGtaMinimapVectorBlocks(canvas, widthPx.toFloat(), heightPx.toFloat(), density)

        // 3. Hitung minNormX, maxNormX, minNormY, maxNormY dari SELURUH rute perjalanan
        val nonEmptyRoutes = allRoutes.filter { it.isNotEmpty() }
        var minX = 1.0
        var maxX = 0.0
        var minY = 1.0
        var maxY = 0.0
        var totalPointCount = 0

        for (route in nonEmptyRoutes) {
            for ((lon, lat) in route) {
                val nx = lonToNormX(lon)
                val ny = latToNormY(lat)
                if (nx < minX) minX = nx
                if (nx > maxX) maxX = nx
                if (ny < minY) minY = ny
                if (ny > maxY) maxY = ny
                totalPointCount++
            }
        }

        if (totalPointCount == 0 && lastLon != null && lastLat != null) {
            val nx = lonToNormX(lastLon)
            val ny = latToNormY(lastLat)
            minX = nx
            maxX = nx
            minY = ny
            maxY = ny
            totalPointCount = 1
        }

        // Close-Up Zoom (+1.75 level lebih dalam dari fit-bounds normal ala minimap GTA VI)
        // Fokus ke area terpadat / rute terbaru agar lekukan garis neon pink & titik-titik riwayat terlihat besar, tegas, dan detail
        val padW = widthPx * 0.14
        val padH = heightPx * 0.14
        val availW = max(32.0, widthPx - padW * 2.0)
        val availH = max(32.0, heightPx - padH * 2.0)
        val spanX = max(maxX - minX, 1e-6)
        val spanY = max(maxY - minY, 1e-6)
        val closeUpLevels = 1.75 + (zoomBias.toDouble() * 0.65)
        val zoomFactor = 2.0.pow(closeUpLevels)
        val baseScale = min(availW / spanX, availH / spanY) * zoomFactor

        var centerNormX = (minX + maxX) / 2.0
        var centerNormY = (minY + maxY) / 2.0
        val latestRoute = nonEmptyRoutes.lastOrNull()
        if (latestRoute != null && latestRoute.isNotEmpty() && zoomBias >= 0) {
            var rMinX = 1.0
            var rMaxX = 0.0
            var rMinY = 1.0
            var rMaxY = 0.0
            for ((lon, lat) in latestRoute) {
                val nx = lonToNormX(lon)
                val ny = latToNormY(lat)
                if (nx < rMinX) rMinX = nx
                if (nx > rMaxX) rMaxX = nx
                if (ny < rMinY) rMinY = ny
                if (ny > rMaxY) rMaxY = ny
            }
            val latestCx = (rMinX + rMaxX) / 2.0
            val latestCy = (rMinY + rMaxY) / 2.0
            centerNormX = centerNormX * 0.35 + latestCx * 0.65
            centerNormY = centerNormY * 0.35 + latestCy * 0.65
        }
        val centerX = widthPx / 2.0
        val centerY = heightPx / 2.0

        val projectedRoutes = ArrayList<List<Pair<Float, Float>>>(nonEmptyRoutes.size)
        val maxPtsPerRoute = if (nonEmptyRoutes.size <= 1) {
            220
        } else {
            (1200 / nonEmptyRoutes.size).coerceIn(24, 140)
        }

        for (route in nonEmptyRoutes) {
            val sampled = downsampleRoute(route, maxPtsPerRoute)
            val pts = ArrayList<Pair<Float, Float>>(sampled.size)
            for ((lon, lat) in sampled) {
                val sx = (centerX + (lonToNormX(lon) - centerNormX) * baseScale).toFloat()
                val sy = (centerY + (latToNormY(lat) - centerNormY) * baseScale).toFloat()
                pts.add(Pair(sx, sy))
            }
            if (pts.isNotEmpty()) {
                projectedRoutes.add(pts)
            }
        }

        // 4. Gambar seluruh jaringan garis rute Neon Pink Glow (#FF1E90 + #FF2A9D + #FF52B4)
        val outerGlowPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 6.8f * density
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
            color = COLOR_PINK_OUTER
            maskFilter = BlurMaskFilter(3.0f * density, BlurMaskFilter.Blur.NORMAL)
        }
        val middlePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 3.8f * density
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
            color = COLOR_PINK_MID
        }
        val corePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 2.4f * density
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
            color = COLOR_PINK_CORE
        }

        for (pts in projectedRoutes) {
            if (pts.size < 2) continue
            val routePath = Path().apply {
                moveTo(pts[0].first, pts[0].second)
                for (i in 1 until pts.size) {
                    lineTo(pts[i].first, pts[i].second)
                }
            }
            canvas.drawPath(routePath, outerGlowPaint)
            canvas.drawPath(routePath, middlePaint)
            canvas.drawPath(routePath, corePaint)
        }

        // 5. Gambar titik-titik riwayat perjalanan (#FF85C8 ber-outline putih tipis)
        // + 1 Panah Awal Hitam-Putih & 1 Titik Pink Akhir (ANTI NUMPUK!)
        if (projectedRoutes.isNotEmpty()) {
            val dotGlowPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = 0x40FF1E90
            }
            val dotFillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = COLOR_PINK_PULSE_DOT
            }
            val dotStrokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 0.9f * density
                color = 0xD9FFFFFF.toInt()
            }

            if (projectedRoutes.size > 1) {
                for (pts in projectedRoutes) {
                    val (sx, sy) = pts.first()
                    canvas.drawCircle(sx, sy, 5.2f * density, dotGlowPaint)
                    canvas.drawCircle(sx, sy, 2.7f * density, dotFillPaint)
                    canvas.drawCircle(sx, sy, 2.7f * density, dotStrokePaint)

                    if (pts.size >= 2) {
                        val (ex, ey) = pts.last()
                        canvas.drawCircle(ex, ey, 5.2f * density, dotGlowPaint)
                        canvas.drawCircle(ex, ey, 2.7f * density, dotFillPaint)
                        canvas.drawCircle(ex, ey, 2.7f * density, dotStrokePaint)
                    }
                }
            }

            val firstRoute = projectedRoutes.first()
            val lastRoute = projectedRoutes.last()
            val (sx, sy) = firstRoute.first()
            val (ex, ey) = lastRoute.last()

            if (lastRoute.size >= 2) {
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
                    5.4f * density,
                    Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        style = Paint.Style.FILL
                        color = COLOR_START_DARK
                    }
                )
                canvas.drawCircle(
                    ex,
                    ey,
                    4.1f * density,
                    Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        style = Paint.Style.FILL
                        color = COLOR_PINK_CORE
                    }
                )
            }

            var angleRad = (-PI / 4.0).toFloat()
            for (i in 1 until firstRoute.size) {
                val dx = firstRoute[i].first - sx
                val dy = firstRoute[i].second - sy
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
                    color = 0xD90A0E14.toInt()
                }
            )
            canvas.drawText(
                readyText,
                pillRect.left + 8f * density,
                pillRect.bottom - 6f * density,
                readyPaint
            )
        }

        // 6. Badge Jarak di Pojok Kiri Atas (mis. "263,0 km" atau "4,54 km")
        if (projectedRoutes.isNotEmpty() && badgeDistanceMeters > 0.0) {
            val distText = formatDistanceBadge(badgeDistanceMeters, useMiles)
            val distTextPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = COLOR_TEXT
                textSize = 9.8f * density
                isFakeBoldText = true
            }
            val dtw = distTextPaint.measureText(distText)
            val dRect = RectF(
                6f * density,
                6f * density,
                6f * density + dtw + 12f * density,
                6f * density + 18f * density
            )
            canvas.drawRoundRect(
                dRect,
                9f * density,
                9f * density,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.FILL
                    color = 0xE00A0E14.toInt()
                }
            )
            canvas.drawText(
                distText,
                dRect.left + 6f * density,
                dRect.bottom - 5.2f * density,
                distTextPaint
            )
        }

        // 7. Badge Kompas N Bulat Hitam-Putih di Pojok Kanan Atas
        val compRadius = 10f * density
        val compCx = widthPx - compRadius - 6f * density
        val compCy = compRadius + 6f * density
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
                color = 0x45F1F5F4
            }
        )
        val nPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFFFFFFFF.toInt()
            textSize = 9.2f * density
            isFakeBoldText = true
            textAlign = Paint.Align.CENTER
        }
        canvas.drawText("N", compCx, compCy + 3.3f * density, nPaint)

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

    /**
     * Gambar jaringan jalan vektor lebar & blok gedung 3D perspektif GTA VI
     * tanpa satu pun label teks nama desa/kota yang bertabrakan.
     */
    private fun drawGtaMinimapVectorBlocks(
        canvas: Canvas,
        w: Float,
        h: Float,
        density: Float
    ) {
        // Taman / Landuse halus (#1F2633)
        val parkPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            color = COLOR_GTA_PARK
        }
        val parkPath = Path().apply {
            moveTo(0f, 0f)
            lineTo(w * 0.34f, 0f)
            lineTo(w * 0.26f, h * 0.32f)
            lineTo(0f, h * 0.38f)
            close()
        }
        canvas.drawPath(parkPath, parkPaint)

        // Kanal air gelap (#11151E)
        val waterPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            color = COLOR_GTA_WATER
        }
        val waterPath = Path().apply {
            moveTo(w * 0.76f, 0f)
            lineTo(w, 0f)
            lineTo(w, h * 0.26f)
            lineTo(w * 0.68f, h * 0.18f)
            close()
        }
        canvas.drawPath(waterPath, waterPaint)

        // Blok gedung 3D lembut (#262C3A + roof #2C3344)
        val wallPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            color = COLOR_GTA_BLDG_WALL
        }
        val roofPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            color = COLOR_GTA_BLDG_ROOF
        }
        val blocks = listOf(
            RectF(w * 0.08f, h * 0.50f, w * 0.34f, h * 0.84f),
            RectF(w * 0.56f, h * 0.42f, w * 0.88f, h * 0.78f),
            RectF(w * 0.46f, h * 0.10f, w * 0.70f, h * 0.30f)
        )
        val shift = 3.2f * density
        for (b in blocks) {
            canvas.drawRoundRect(b, 4f * density, 4f * density, wallPaint)
            val roof = RectF(b.left - shift * 0.4f, b.top - shift, b.right - shift * 0.4f, b.bottom - shift)
            canvas.drawRoundRect(roof, 4f * density, 4f * density, roofPaint)
        }

        // Jaringan jalan raya & arteria vektor lebar (#32394A dengan casing #252B38)
        val roadPath = Path().apply {
            moveTo(-10f, h * 0.44f)
            quadTo(w * 0.48f, h * 0.36f, w + 10f, h * 0.32f)
            moveTo(w * 0.40f, -10f)
            quadTo(w * 0.44f, h * 0.50f, w * 0.52f, h + 10f)
            moveTo(w * 0.18f, h + 10f)
            lineTo(w * 0.84f, -10f)
        }
        canvas.drawPath(
            roadPath,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 12f * density
                strokeCap = Paint.Cap.ROUND
                strokeJoin = Paint.Join.ROUND
                color = COLOR_GTA_ROAD_CASING
            }
        )
        canvas.drawPath(
            roadPath,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 8.8f * density
                strokeCap = Paint.Cap.ROUND
                strokeJoin = Paint.Join.ROUND
                color = COLOR_GTA_ROAD_FILL
            }
        )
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
