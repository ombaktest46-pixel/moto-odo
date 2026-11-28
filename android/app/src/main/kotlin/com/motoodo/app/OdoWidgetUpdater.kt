package com.motoodo.app

import android.Manifest
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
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
import androidx.core.graphics.drawable.DrawableCompat
import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale
import kotlin.math.PI
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.roundToLong
import kotlin.math.tan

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

data class WidgetStateSnapshot(
    val totalMeters: Double,
    val useMiles: Boolean,
    val highContrast: Boolean,
    val autoTracking: Boolean,
    val isRunning: Boolean,
    val isPaused: Boolean,
    val hasLocationPermission: Boolean,
    val bikeName: String,
    val maintenance: Map<String, WidgetMaintEntry>,
    val routePoints: List<Pair<Double, Double>>
)

object OdoWidgetUpdater {
    const val PREFS_NAME = "odo"
    const val ACTION_TOGGLE_TRACKING = "com.motoodo.app.ACTION_WIDGET_TOGGLE_TRACKING"
    const val ACTION_REFRESH = "com.motoodo.app.ACTION_WIDGET_REFRESH"
    const val EXTRA_NAV_TARGET = "odo_nav_target"
    const val NAV_DASHBOARD = "dashboard"
    const val NAV_HISTORY = "history"
    const val NAV_MAINTENANCE = "maintenance"
    const val NAV_START_TRACKING = "start_tracking"

    private val COLOR_ACTIVE = 0xFF49CDA5.toInt()
    private val COLOR_BACKGROUND = 0xFF0B1112.toInt()
    private val COLOR_GRID = 0xFF1E3234.toInt()
    private val COLOR_INFO = 0xFF4C9EFF.toInt()
    private val COLOR_TEXT = 0xFFF1F5F4.toInt()
    private val COLOR_SECONDARY = 0xFFB2C2BE.toInt()
    private val COLOR_MUTED = 0xFF708781.toInt()
    private val COLOR_WARNING = 0xFFE6A23C.toInt()
    private const val COLOR_BORDER = 0x1AF1F5F4
    private const val COLOR_BORDER_HC = 0x3DF1F5F4

    private val defaultMaintenanceSpecs = listOf(
        Triple("oil", "Oli Mesin", 2500.0),
        Triple("brake", "Kampas Rem", 6000.0),
        Triple("wheel", "Ban Motor", 12000.0),
        Triple("service", "Servis Berkala", 4000.0)
    )

    fun updateAllWidgets(context: Context) {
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

        val largeComponent = ComponentName(appContext, OdoWidgetLargeProvider::class.java)
        val largeIds = manager.getAppWidgetIds(largeComponent)
        if (largeIds != null && largeIds.isNotEmpty()) {
            for (widgetId in largeIds) {
                val options = manager.getAppWidgetOptions(widgetId)
                val views = buildLargeRemoteViews(appContext, snapshot, options)
                manager.updateAppWidget(widgetId, views)
            }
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
        appWidgetIds: IntArray
    ) {
        val appContext = context.applicationContext
        val snapshot = readSnapshot(appContext)
        for (widgetId in appWidgetIds) {
            val options = manager.getAppWidgetOptions(widgetId)
            manager.updateAppWidget(widgetId, buildLargeRemoteViews(appContext, snapshot, options))
        }
    }

    fun handleToggleTracking(context: Context) {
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
            updateAllWidgets(appContext)
        } else {
            if (!hasPerm) {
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
            updateAllWidgets(appContext)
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
        val routePoints = resolveBestRoute(prefs, isRunning)

        return WidgetStateSnapshot(
            totalMeters = totalMeters,
            useMiles = useMiles,
            highContrast = highContrast,
            autoTracking = autoTracking,
            isRunning = isRunning,
            isPaused = isPaused,
            hasLocationPermission = hasPerm,
            bikeName = bikeName,
            maintenance = maintMap,
            routePoints = routePoints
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
        if (!intervalKm.isFinite() || intervalKm <= 0.0) return WidgetMaintUrgency.SAFE
        val safeLast = if (lastServiceKm.isFinite() && lastServiceKm >= 0.0) lastServiceKm else 0.0
        val used = max(0.0, currentOdoKm - safeLast)
        val remaining = intervalKm - used
        if (remaining <= 0.0) return WidgetMaintUrgency.OVERDUE
        if (remaining <= min(300.0, intervalKm * 0.20)) return WidgetMaintUrgency.DUE_SOON
        return WidgetMaintUrgency.SAFE
    }

    private fun resolveBestRoute(
        prefs: android.content.SharedPreferences,
        isRunning: Boolean
    ): List<Pair<Double, Double>> {
        if (isRunning) {
            val activePts = parseRouteCoordinates(prefs.getString("activeRoute", null))
            if (activePts.size >= 2) return activePts
        }
        val rawHistory = prefs.getString("history", null)
        if (!rawHistory.isNullOrBlank()) {
            try {
                val arr = JSONArray(rawHistory)
                for (i in arr.length() - 1 downTo 0) {
                    val tripObj = arr.optJSONObject(i) ?: continue
                    val routeArr = tripObj.optJSONArray("route") ?: continue
                    val pts = parseRouteArray(routeArr)
                    if (pts.size >= 2) return pts
                }
            } catch (_: Exception) {
            }
        }
        return emptyList()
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

        val maintSummary = applyMaintenanceIcons(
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
            buildTogglePendingIntent(context, OdoWidgetSmallProvider::class.java, 7103)
        )

        return views
    }

    private fun buildLargeRemoteViews(
        context: Context,
        snapshot: WidgetStateSnapshot,
        options: Bundle?
    ): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.odo_widget_large)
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
        views.setContentDescription(
            R.id.widget_large_odo_area,
            "Odometer $odoStr $unitStr. Ketuk untuk membuka Dashboard."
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

        val maintSummary = applyMaintenanceIcons(
            views = views,
            maintenance = snapshot.maintenance,
            oilIconId = R.id.widget_large_icon_oil,
            oilBadgeId = R.id.widget_large_badge_oil,
            brakeIconId = R.id.widget_large_icon_brake,
            brakeBadgeId = R.id.widget_large_badge_brake,
            wheelIconId = R.id.widget_large_icon_wheel,
            wheelBadgeId = R.id.widget_large_badge_wheel,
            serviceIconId = R.id.widget_large_icon_service,
            serviceBadgeId = R.id.widget_large_badge_service
        )
        views.setContentDescription(R.id.widget_large_maint_area, maintSummary)

        val widgetWidthDp = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, 320)
            ?.takeIf { it > 0 } ?: 320
        val widgetHeightDp = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 144)
            ?.takeIf { it > 0 } ?: 144
        val mapWidthDp = ((widgetWidthDp - 24) * 0.45).roundToInt().coerceIn(110, 260)
        val mapHeightDp = (widgetHeightDp - 24).coerceIn(96, 220)
        val routeBitmap = renderRouteBitmap(
            context = context,
            widthDp = mapWidthDp,
            heightDp = mapHeightDp,
            routePoints = snapshot.routePoints,
            highContrast = snapshot.highContrast
        )
        views.setImageViewBitmap(R.id.widget_large_map_image, routeBitmap)

        views.setOnClickPendingIntent(
            R.id.widget_large_odo_area,
            buildLaunchPendingIntent(context, 7201, NAV_DASHBOARD)
        )
        views.setOnClickPendingIntent(
            R.id.widget_large_maint_area,
            buildLaunchPendingIntent(context, 7202, NAV_MAINTENANCE)
        )
        views.setOnClickPendingIntent(
            R.id.widget_large_map_area,
            buildLaunchPendingIntent(context, 7203, NAV_HISTORY)
        )
        views.setOnClickPendingIntent(
            R.id.widget_large_gps_toggle,
            buildTogglePendingIntent(context, OdoWidgetLargeProvider::class.java, 7204)
        )

        return views
    }

    private fun applyMaintenanceIcons(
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

    fun renderRouteBitmap(
        context: Context,
        widthDp: Int,
        heightDp: Int,
        routePoints: List<Pair<Double, Double>>,
        highContrast: Boolean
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

        val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            color = COLOR_BACKGROUND
        }
        canvas.drawRect(cardRect, bgPaint)

        val gridPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = max(1f, 1f * density)
            color = COLOR_GRID
        }
        val cols = 5
        for (i in 0..cols) {
            val xTop = (widthPx.toFloat() / cols) * i - 10f * density
            val xBottom = xTop + 20f * density
            canvas.drawLine(xTop, 0f, xBottom, heightPx.toFloat(), gridPaint)
        }
        val rows = 3
        for (j in 1..rows) {
            val yLeft = (heightPx.toFloat() / (rows + 1)) * j - 4f * density
            val yRight = yLeft + 9f * density
            canvas.drawLine(0f, yLeft, widthPx.toFloat(), yRight, gridPaint)
        }

        val screenPts = projectPointsToScreen(
            routePoints = routePoints,
            widthPx = widthPx.toFloat(),
            heightPx = heightPx.toFloat(),
            density = density
        )
        val isPreview = routePoints.size < 2

        if (screenPts.size >= 2) {
            val routePath = Path().apply {
                moveTo(screenPts[0].first, screenPts[0].second)
                for (i in 1 until screenPts.size) {
                    lineTo(screenPts[i].first, screenPts[i].second)
                }
            }
            val linePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 2.8f * density
                strokeCap = Paint.Cap.ROUND
                strokeJoin = Paint.Join.ROUND
                color = if (highContrast) COLOR_ACTIVE else COLOR_INFO
                alpha = if (isPreview) 195 else 255
            }
            canvas.drawPath(routePath, linePaint)

            if (screenPts.size >= 4) {
                val step = max(1, screenPts.size / 4)
                val nodeFill = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.FILL
                    color = if (highContrast) COLOR_ACTIVE else COLOR_INFO
                }
                val nodeCenter = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.FILL
                    color = COLOR_BACKGROUND
                }
                var idx = step
                while (idx < screenPts.size - 1) {
                    val (nx, ny) = screenPts[idx]
                    canvas.drawCircle(nx, ny, 2.8f * density, nodeFill)
                    canvas.drawCircle(nx, ny, 1.2f * density, nodeCenter)
                    idx += step
                }
            }

            val (sx, sy) = screenPts.first()
            val (ex, ey) = screenPts.last()

            val ringPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 1.8f * density
                color = COLOR_BACKGROUND
            }
            val startFill = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = COLOR_ACTIVE
            }
            val coreFill = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = COLOR_TEXT
            }

            canvas.drawCircle(sx, sy, 4.6f * density, startFill)
            canvas.drawCircle(sx, sy, 4.6f * density, ringPaint)
            canvas.drawCircle(sx, sy, 1.7f * density, coreFill)

            val endFill = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = COLOR_INFO
            }
            canvas.drawCircle(ex, ey, 3.8f * density, endFill)
            canvas.drawCircle(ex, ey, 3.8f * density, ringPaint)

            val pinDrawable = ContextCompat.getDrawable(context, R.drawable.odo_tracking_pin)?.mutate()
            if (pinDrawable != null) {
                DrawableCompat.setTint(pinDrawable, COLOR_TEXT)
                val pinSize = (18f * density).roundToInt()
                val marginPx = (4f * density).roundToInt()
                val maxLeft = max(marginPx, widthPx - pinSize - marginPx)
                val minBottom = pinSize + (3f * density).roundToInt()
                val maxBottom = max(minBottom, heightPx - marginPx)
                val left = (ex - pinSize / 2f).roundToInt().coerceIn(marginPx, maxLeft)
                val bottom = (ey - 2f * density).roundToInt().coerceIn(minBottom, maxBottom)
                val top = bottom - pinSize
                pinDrawable.setBounds(left, top, left + pinSize, bottom)
                pinDrawable.draw(canvas)
            }
        }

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

    private fun projectPointsToScreen(
        routePoints: List<Pair<Double, Double>>,
        widthPx: Float,
        heightPx: Float,
        density: Float
    ): List<Pair<Float, Float>> {
        if (routePoints.size < 2) {
            return listOf(
                Pair(widthPx * 0.16f, heightPx * 0.78f),
                Pair(widthPx * 0.36f, heightPx * 0.58f),
                Pair(widthPx * 0.54f, heightPx * 0.65f),
                Pair(widthPx * 0.72f, heightPx * 0.44f),
                Pair(widthPx * 0.84f, heightPx * 0.32f)
            )
        }

        val sampled = downsampleRoute(routePoints, 180)
        val projected = ArrayList<Pair<Double, Double>>(sampled.size)
        var minX = Double.POSITIVE_INFINITY
        var maxX = Double.NEGATIVE_INFINITY
        var minY = Double.POSITIVE_INFINITY
        var maxY = Double.NEGATIVE_INFINITY

        for ((lon, lat) in sampled) {
            val x = Math.toRadians(lon)
            val latRad = Math.toRadians(lat.coerceIn(-85.0, 85.0))
            val y = ln(tan(PI / 4.0 + latRad / 2.0))
            projected.add(Pair(x, y))
            if (x < minX) minX = x
            if (x > maxX) maxX = x
            if (y < minY) minY = y
            if (y > maxY) maxY = y
        }

        val padSide = 14f * density
        val padTop = 23f * density
        val padBottom = 13f * density
        val availW = max(16f, widthPx - padSide * 2f).toDouble()
        val availH = max(16f, heightPx - padTop - padBottom).toDouble()
        val spanX = max(maxX - minX, 1e-7)
        val spanY = max(maxY - minY, 1e-7)
        val scale = min(availW / spanX, availH / spanY)
        val cx = (minX + maxX) / 2.0
        val cy = (minY + maxY) / 2.0
        val centerX = widthPx / 2.0
        val centerY = padTop + availH / 2.0

        return projected.map { (px, py) ->
            val sx = (centerX + (px - cx) * scale).toFloat()
            val sy = (centerY - (py - cy) * scale).toFloat()
            Pair(sx, sy)
        }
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

    private fun buildTogglePendingIntent(
        context: Context,
        providerClass: Class<*>,
        requestCode: Int
    ): PendingIntent {
        val intent = Intent(context, providerClass).apply {
            action = ACTION_TOGGLE_TRACKING
        }
        return PendingIntent.getBroadcast(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }
}
