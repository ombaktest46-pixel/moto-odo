package com.motoodo.app

import android.Manifest
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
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
import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale
import kotlin.math.PI
import kotlin.math.atan2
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
    val gpsAvailable: Boolean,
    val bikeName: String,
    val maintenance: Map<String, WidgetMaintEntry>,
    val allRoutes: List<List<Pair<Double, Double>>>,
    val displayRoute: List<Pair<Double, Double>>,
    val displayDistanceMeters: Double,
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
    private val COLOR_GTA_ROAD_CASING = 0xFF3E465C.toInt()

    // Garis Rute Neon Pink Menyala (GTA VI GPS Line — 2 Solid Layers Tanpa Blur Berat)
    private val COLOR_PINK_OUTER = 0x4DFF2A9D.toInt() // Layer 1 Outer Glow: #FF2A9D opacity 30%
    private val COLOR_PINK_CORE = 0xFFFF4DB2.toInt()  // Layer 2 Core Neon: #FF4DB2 opacity 100%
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
        val smallComponent = ComponentName(appContext, OdoWidgetSmallProvider::class.java)
        val smallIds = manager.getAppWidgetIds(smallComponent)
        val largeIds = resolveAllLargeWidgetIds(appContext, manager)
        if (smallIds.isEmpty() && largeIds.isEmpty()) {
            pendingResult?.finish()
            return
        }
        val snapshot = readSnapshot(appContext)
        if (smallIds.isNotEmpty()) {
            for (widgetId in smallIds) {
                val views = buildSmallRemoteViews(appContext, snapshot)
                manager.updateAppWidget(widgetId, views)
            }
        }

        if (largeIds.isNotEmpty()) {
            updateLargeWidgets(appContext, manager, largeIds, pendingResult, snapshot)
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
        pendingResult: BroadcastReceiver.PendingResult? = null,
        snapshot: WidgetStateSnapshot = readSnapshot(context)
    ) {
        val appContext = context.applicationContext
        for (widgetId in appWidgetIds) {
            val options = manager.getAppWidgetOptions(widgetId)
            manager.updateAppWidget(
                widgetId,
                buildLargeRemoteViews(appContext, snapshot, options)
            )
        }

        pendingResult?.finish()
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
        updateAllWidgets(appContext, pendingResult)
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

    private var watchingGps = false

    // Keep both surfaces in sync while the process lives, including after leaving the activity.
    fun observeGps(context: Context) {
        if (watchingGps) return
        val app = context.applicationContext
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                TelemetryService.sink?.success(mapOf("gpsAvailable" to gpsAvailable(app)))
                updateAllWidgets(app)
            }
        }
        ContextCompat.registerReceiver(app, receiver,
            IntentFilter(LocationManager.PROVIDERS_CHANGED_ACTION), ContextCompat.RECEIVER_NOT_EXPORTED)
        watchingGps = true
    }

    fun gpsAvailable(context: Context): Boolean {
        val manager = context.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        return ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED && manager.isProviderEnabled(LocationManager.GPS_PROVIDER)
    }

    private fun readSnapshot(context: Context): WidgetStateSnapshot {
        observeGps(context)
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val totalMeters = prefs.getFloat("total", 0f).toDouble().coerceAtLeast(0.0)
        val tripAMeters = prefs.getFloat("tripA", 0f).toDouble().coerceAtLeast(0.0)
        val useMiles = prefs.getBoolean("useMiles", false)
        val highContrast = prefs.getBoolean("highContrast", false)
        val autoTracking = prefs.getBoolean("autoTracking", true)
        val isRunning = prefs.contains("activeStart")
        val bikeName = prefs.getString("bikeName", null)
            ?.trim()
            ?.takeIf { it.isNotEmpty() }
            ?: "MOTO ODO"

        val odoKm = totalMeters / 1000.0
        val maintMap = parseMaintenance(prefs.getString("widgetMaintenance", null), odoKm)
        val allSelection = resolveAllRoutesSelection(prefs, isRunning)

        val mapZoomBias = prefs.getInt("widgetMapZoomBias", 0).coerceIn(-4, 4)

        return WidgetStateSnapshot(
            totalMeters = totalMeters,
            tripAMeters = tripAMeters,
            useMiles = useMiles,
            highContrast = highContrast,
            autoTracking = autoTracking,
            gpsAvailable = gpsAvailable(context),
            bikeName = bikeName,
            maintenance = maintMap,
            allRoutes = allSelection.allRoutes,
            displayRoute = allSelection.displayRoute,
            displayDistanceMeters = allSelection.displayDistanceMeters,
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
        var meaningfulRoute: List<Pair<Double, Double>> = emptyList()
        var meaningfulDist = 0.0
        var longestRoute: List<Pair<Double, Double>> = emptyList()
        var longestDist = 0.0
        var newestStart = Long.MIN_VALUE

        val rawHistory = prefs.getString("history", null)
        if (!rawHistory.isNullOrBlank()) {
            try {
                val arr = JSONArray(rawHistory)
                for (i in 0 until arr.length()) {
                    val tripObj = arr.optJSONObject(i) ?: continue
                    val dist = tripObj.optDouble("distance", 0.0).coerceAtLeast(0.0)
                    val routeArr = tripObj.optJSONArray("route") ?: continue
                    val pts = parseRouteArray(routeArr)
                    if (pts.isNotEmpty()) {
                        routes.add(pts)
                        if (pts.size >= 2) {
                            val start = tripObj.optLong("start", 0L)
                            if (dist >= 100.0 && start >= newestStart) {
                                newestStart = start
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
            if (activePts.isNotEmpty()) {
                routes.add(activePts)
            }
            if (activePts.size >= 2 && (activeDist >= 50.0 || displayRoute.isEmpty())) {
                displayRoute = activePts
                displayDist = activeDist
            }
        }

        return WidgetAllRoutesSelection(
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

        val warning = snapshot.autoTracking && !snapshot.gpsAvailable
        views.setImageViewResource(R.id.widget_small_gps_dot, when {
            warning -> R.drawable.odo_widget_dot_danger
            snapshot.autoTracking -> R.drawable.odo_widget_dot_active
            else -> R.drawable.odo_widget_dot_muted
        })
        val label = if (snapshot.autoTracking) "Auto ON" else "Auto OFF"
        views.setTextViewText(R.id.widget_small_gps_label, label)
        views.setTextColor(R.id.widget_small_gps_label, if (warning) COLOR_DANGER else COLOR_SECONDARY)
        views.setImageViewResource(R.id.widget_small_switch_icon,
            if (snapshot.autoTracking) R.drawable.odo_widget_switch_on else R.drawable.odo_widget_switch_off)
        views.setContentDescription(R.id.widget_small_toggle_area,
            if (warning) "Auto Track ON, GPS tidak tersedia" else label)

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

        val warning = snapshot.autoTracking && !snapshot.gpsAvailable
        val state = if (snapshot.autoTracking) "ON" else "OFF"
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
        views.setInt(R.id.widget_large_auto_toggle, "setBackgroundResource", pill)
        views.setImageViewResource(R.id.widget_large_auto_dot, dot)
        views.setTextViewText(R.id.widget_large_auto_state, state)
        views.setTextColor(R.id.widget_large_auto_state, when {
            warning -> COLOR_DANGER
            snapshot.autoTracking -> COLOR_ACTIVE
            else -> COLOR_MUTED
        })
        views.setContentDescription(R.id.widget_large_auto_toggle,
            if (warning) "Auto Track ON, GPS tidak tersedia" else "Auto Track $state")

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

        val landscape = context.resources.configuration.orientation ==
            android.content.res.Configuration.ORIENTATION_LANDSCAPE
        val widthKey = if (landscape) AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH else AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH
        val heightKey = if (landscape) AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT else AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT
        val widgetWidthDp = options?.getInt(widthKey, 320)
            ?.takeIf { it > 0 } ?: 320
        val widgetHeightDp = options?.getInt(heightKey, 144)
            ?.takeIf { it > 0 } ?: 144
        val mapWidthDp = ((widgetWidthDp - 24) * 0.50).roundToInt().coerceIn(120, 260)
        val mapHeightDp = (widgetHeightDp - 24).coerceIn(104, 220)

        val routeBitmap = renderAllRoutesGtaBitmap(
            context = context,
            widthDp = mapWidthDp,
            heightDp = mapHeightDp,
            allRoutes = snapshot.allRoutes,
            displayRoute = snapshot.displayRoute,
            badgeDistanceMeters = snapshot.displayDistanceMeters,
            useMiles = snapshot.useMiles,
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

    // Offline, north-up route overview for the launcher.
    fun renderAllRoutesGtaBitmap(
        context: Context,
        widthDp: Int,
        heightDp: Int,
        allRoutes: List<List<Pair<Double, Double>>>,
        badgeDistanceMeters: Double = 0.0,
        useMiles: Boolean = false,
        displayRoute: List<Pair<Double, Double>>,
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

        // North-up Mercator overview. Draw only recorded geometry and use one scale for both axes.
        val points = downsampleRoute(displayRoute, 600).map { (lon, lat) ->
            Pair(lonToNormX(lon), latToNormY(lat))
        }
        val minX = points.minOfOrNull { it.first } ?: 0.0
        val maxX = points.maxOfOrNull { it.first } ?: minX
        val minY = points.minOfOrNull { it.second } ?: 0.0
        val maxY = points.maxOfOrNull { it.second } ?: minY
        val padding = 14f * density
        val top = 28f * density
        val bottom = h - 30f * density
        val scale = min((w - 2 * padding) / (maxX - minX).coerceAtLeast(1e-8),
            (bottom - top) / (maxY - minY).coerceAtLeast(1e-8)) * 1.28.pow(zoomBias)
        fun project(x: Double, y: Double) = Pair(
            (w / 2 + (x - (minX + maxX) / 2) * scale).toFloat(),
            ((top + bottom) / 2 + (y - (minY + maxY) / 2) * scale).toFloat()
        )
        val screenPts = points.map { (x, y) -> project(x, y) }
        val historyPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 2f * density
            strokeJoin = Paint.Join.ROUND
            color = COLOR_GTA_ROAD_CASING
        }
        for (route in allRoutes) {
            if (screenPts.size < 2 || route === displayRoute || route.size < 2) continue
            val trace = downsampleRoute(route, 160).map { (lon, lat) ->
                project(lonToNormX(lon), latToNormY(lat))
            }
            canvas.drawPath(buildSmoothAndroidPath(trace), historyPaint)
        }
        if (screenPts.size < 2) {
            val label = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = COLOR_SECONDARY
                textSize = 11f * density
                textAlign = Paint.Align.CENTER
            }
            canvas.drawText("Belum ada rute", w / 2, h / 2, label)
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
