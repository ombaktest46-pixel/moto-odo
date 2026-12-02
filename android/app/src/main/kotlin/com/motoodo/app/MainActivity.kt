package com.motoodo.app

import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.OpenableColumns
import android.view.WindowManager
import androidx.core.content.ContextCompat
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val REQ_SAVE_DOCUMENT = 4101
        private const val REQ_OPEN_DOCUMENT = 4102
    }

    private var pendingSaveResult: MethodChannel.Result? = null
    private var pendingSaveContent: String? = null
    private var pendingOpenResult: MethodChannel.Result? = null
    private var pendingNavTarget: String? = null
    private var pendingLocationResult: MethodChannel.Result? = null

    private fun ensureLocationEnabled(result: MethodChannel.Result) {
        if (pendingLocationResult != null) {
            result.success(false)
            return
        }
        pendingLocationResult = result
        val request = com.google.android.gms.location.LocationSettingsRequest.Builder()
            .addLocationRequest(com.google.android.gms.location.LocationRequest.Builder(
                com.google.android.gms.location.Priority.PRIORITY_HIGH_ACCURACY, 5000L).build())
            .setAlwaysShow(true).build()
        com.google.android.gms.location.LocationServices.getSettingsClient(this)
            .checkLocationSettings(request)
            .addOnSuccessListener {
                pendingLocationResult?.success(true)
                pendingLocationResult = null
            }
            .addOnFailureListener { error ->
                if (error is com.google.android.gms.common.api.ResolvableApiException) {
                    try {
                        error.startResolutionForResult(this, 4103)
                    } catch (_: Exception) {
                        pendingLocationResult?.success(false)
                        pendingLocationResult = null
                    }
                } else {
                    pendingLocationResult?.success(false)
                    pendingLocationResult = null
                }
            }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        installSplashScreen()
        super.onCreate(savedInstanceState)
        OdoWidgetUpdater.observeGps(this)
        captureWidgetIntent(intent, dispatchToStream = false)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureWidgetIntent(intent, dispatchToStream = true)
    }

    private fun captureWidgetIntent(sourceIntent: Intent?, dispatchToStream: Boolean) {
        val navTarget = sourceIntent?.getStringExtra(OdoWidgetUpdater.EXTRA_NAV_TARGET)
            ?.trim()
            ?.takeIf { it.isNotEmpty() }
            ?: return
        sourceIntent.removeExtra(OdoWidgetUpdater.EXTRA_NAV_TARGET)
        val sink = TelemetryService.sink
        if (dispatchToStream && sink != null) {
            sink.success(mapOf("navTarget" to navTarget))
        } else {
            pendingNavTarget = navTarget
        }
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        EventChannel(
            engine.dartExecutor.binaryMessenger,
            "com.motoodo.app/telemetry/events"
        ).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                TelemetryService.sink = events
                TelemetryService.onFlutterSinkChanged()
            }

            override fun onCancel(arguments: Any?) {
                TelemetryService.sink = null
                TelemetryService.onFlutterSinkChanged()
            }
        })

        MethodChannel(
            engine.dartExecutor.binaryMessenger,
            "com.motoodo.app/telemetry"
        ).setMethodCallHandler { call, result ->
            try {
                val prefs = getSharedPreferences("odo", 0)
                when (call.method) {
                    "dismissWidgetSession" -> {
                        OdoWidgetUpdater.dismissSession(this)
                        result.success(true)
                    }
                    "ensureLocationEnabled" -> ensureLocationEnabled(result)
                    "preciseLocationGranted" -> {
                        result.success(ContextCompat.checkSelfPermission(this,
                            android.Manifest.permission.ACCESS_FINE_LOCATION) ==
                            android.content.pm.PackageManager.PERMISSION_GRANTED)
                    }
                    "start" -> {
                        if (!prefs.contains("activeStart")) {
                            val nowMs = System.currentTimeMillis()
                            val src = call.argument<String>("source")
                                ?: if (prefs.getBoolean("autoTracking", true)) "auto_track" else "gps"
                            prefs.edit()
                                .putLong("activeStart", nowMs)
                                .putString("activeSessionDay", TelemetryService.localDayKey(nowMs))
                                .putString("activeSessionSource", src)
                                .putString("activeRoute", "[]")
                                .putFloat("activeDistance", 0f)
                                .putFloat("activeTop", 0f)
                                .putBoolean("activePaused", false)
                                .putInt("widgetMapZoomBias", 0)
                                .apply()
                        }
                        ContextCompat.startForegroundService(
                            this,
                            Intent(this, TelemetryService::class.java)
                        )
                        OdoWidgetUpdater.updateAllWidgets(this)
                        result.success(null)
                    }
                    "pause" -> {
                        startService(
                            Intent(this, TelemetryService::class.java).setAction("PAUSE")
                        )
                        result.success(null)
                    }
                    "resume" -> {
                        startService(
                            Intent(this, TelemetryService::class.java).setAction("RESUME")
                        )
                        result.success(null)
                    }
                    "stop" -> {
                        TelemetryService.finishSession(this)
                        OdoWidgetUpdater.updateAllWidgets(this)
                        result.success(null)
                    }
                    "reset" -> {
                        val key = call.argument<String>("trip") ?: "tripA"
                        require(key == "tripA" || key == "tripB")
                        prefs.edit().putFloat(key, 0f).apply()
                        OdoWidgetUpdater.updateAllWidgets(this)
                        result.success(null)
                    }
                    "calibrate" -> {
                        val km = call.argument<Number>("km")!!.toDouble()
                        require(km.isFinite() && km >= 0.0)
                        prefs.edit().putFloat("total", (km * 1000.0).toFloat()).apply()
                        OdoWidgetUpdater.updateAllWidgets(this)
                        result.success(null)
                    }
                    "screen" -> {
                        if (call.argument<Boolean>("enabled") == true) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                        result.success(null)
                    }
                    "history" -> {
                        result.success(prefs.getString("history", "[]"))
                    }
                    "setHistory" -> {
                        val historyJson = call.argument<String>("history") ?: "[]"
                        prefs.edit().putString("history", historyJson).remove("lastAutoTrackSession").apply()
                        OdoWidgetUpdater.updateAllWidgets(this)
                        result.success(null)
                    }
                    "syncWidget" -> {
                        val editor = prefs.edit()
                        call.argument<Boolean>("autoTracking")?.let {
                            if (call.argument<Boolean>("autoChanged") == true) {
                                OdoWidgetUpdater.setAutoTracking(this, it)
                            } else if (!prefs.contains("autoTracking")) {
                                editor.putBoolean("autoTracking", it)
                            }
                        }
                        call.argument<Boolean>("useMiles")?.let {
                            editor.putBoolean("useMiles", it)
                        }
                        call.argument<Boolean>("highContrast")?.let {
                            editor.putBoolean("highContrast", it)
                        }
                        call.argument<String>("bikeName")?.let {
                            editor.putString("bikeName", it)
                        }
                        call.argument<String>("maintenance")?.let {
                            editor.putString("widgetMaintenance", it)
                        }
                        call.argument<Number>("fuelEfficiency")?.toFloat()?.let {
                            if (it.isFinite() && it > 0f) editor.putFloat("fuelEfficiency", it)
                        }
                        call.argument<Number>("fuelPrice")?.toFloat()?.let {
                            if (it.isFinite() && it >= 0f) editor.putFloat("fuelPrice", it)
                        }
                        editor.apply()
                        OdoWidgetUpdater.updateAllWidgets(this)
                        result.success(true)
                    }
                    "requestPinWidget" -> {
                        OdoWidgetUpdater.updateAllWidgets(this)
                        val manager = AppWidgetManager.getInstance(this)
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                            manager.isRequestPinAppWidgetSupported
                        ) {
                            val provider = ComponentName(this, MotoOdoWidgetProvider::class.java)
                            val pinned = try {
                                manager.requestPinAppWidget(provider, null, null)
                            } catch (_: Exception) {
                                false
                            }
                            result.success(
                                mapOf(
                                    "supported" to true,
                                    "pinned" to pinned
                                )
                            )
                        } else {
                            result.success(
                                mapOf(
                                    "supported" to false,
                                    "pinned" to false
                                )
                            )
                        }
                    }
                    "snapshot" -> {
                        val isRunning = prefs.contains("activeStart")
                        val isPaused = isRunning && prefs.getBoolean("activePaused", false)
                        val consumedNav = pendingNavTarget
                        pendingNavTarget = null
                        val widgetChangedAuto = prefs.getBoolean("widgetChangedAutoTracking", false)
                        val widgetAutoVal: Boolean? = if (widgetChangedAuto) {
                            prefs.edit().putBoolean("widgetChangedAutoTracking", false).apply()
                            prefs.getBoolean("autoTracking", true)
                        } else {
                            null
                        }
                        val payload = HashMap<String, Any?>()
                        payload["total"] = prefs.getFloat("total", 0f).toDouble()
                        payload["tripA"] = prefs.getFloat("tripA", 0f).toDouble()
                        payload["tripB"] = prefs.getFloat("tripB", 0f).toDouble()
                        payload["history"] = prefs.getString("history", "[]") ?: "[]"
                        payload["activeRoute"] = prefs.getString("activeRoute", "[]") ?: "[]"
                        payload["activeDistance"] = if (isRunning) {
                            prefs.getFloat("activeDistance", 0f).toDouble()
                        } else {
                            0.0
                        }
                        payload["dismissedSession"] = prefs.getString("dismissedSession", null)
                        payload["lastAutoTrackSession"] = OdoWidgetUpdater.lastAutoSession(prefs)?.toString()
                        payload["running"] = isRunning
                        payload["gpsAvailable"] = OdoWidgetUpdater.gpsAvailable(this)
                        payload["paused"] = isPaused
                        if (prefs.contains("lastHeading")) {
                            payload["heading"] = prefs.getFloat("lastHeading", 0f).toDouble()
                        }
                        if (prefs.contains("lastLon") && prefs.contains("lastLat")) {
                            payload["lastLon"] = prefs.getFloat("lastLon", 106.82715f).toDouble()
                            payload["lastLat"] = prefs.getFloat("lastLat", -6.17539f).toDouble()
                        }
                        if (consumedNav != null) {
                            payload["navTarget"] = consumedNav
                        }
                        if (widgetAutoVal != null) {
                            payload["widgetAutoTracking"] = widgetAutoVal
                        }
                        result.success(payload)
                    }
                    "replaceData" -> {
                        val totalMeters = (call.argument<Number>("total")?.toDouble() ?: 0.0)
                            .coerceAtLeast(0.0)
                        val tripAMeters = (call.argument<Number>("tripA")?.toDouble() ?: 0.0)
                            .coerceAtLeast(0.0)
                        val tripBMeters = (call.argument<Number>("tripB")?.toDouble() ?: 0.0)
                            .coerceAtLeast(0.0)
                        val historyJson = call.argument<String>("history") ?: "[]"
                        if (TelemetryService.isAlive) {
                            startService(
                                Intent(this, TelemetryService::class.java).setAction("ABORT")
                            )
                        }
                        prefs.edit()
                            .putFloat("total", totalMeters.toFloat())
                            .putFloat("tripA", tripAMeters.toFloat())
                            .putFloat("tripB", tripBMeters.toFloat())
                            .putString("history", historyJson)
                            .remove("lastAutoTrackSession")
                            .remove("activeStart")
                            .remove("activeSessionDay")
                            .remove("activeSessionSource")
                            .remove("activeRoute")
                            .remove("activeDistance")
                            .remove("activeTop")
                            .remove("activePaused")
                            .apply()
                        OdoWidgetUpdater.updateAllWidgets(this)
                        result.success(true)
                    }
                    "saveDocument" -> {
                        if (pendingSaveResult != null) {
                            result.error("BUSY", "Dialog penyimpanan sedang terbuka.", null)
                            return@setMethodCallHandler
                        }
                        val fileName = call.argument<String>("fileName") ?: "moto-odo-backup.json"
                        val mimeType = call.argument<String>("mimeType") ?: "application/json"
                        val content = call.argument<String>("content") ?: ""
                        pendingSaveResult = result
                        pendingSaveContent = content
                        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = mimeType
                            putExtra(Intent.EXTRA_TITLE, fileName)
                        }
                        @Suppress("DEPRECATION")
                        startActivityForResult(intent, REQ_SAVE_DOCUMENT)
                    }
                    "openDocument" -> {
                        if (pendingOpenResult != null) {
                            result.error("BUSY", "Dialog pemilih file sedang terbuka.", null)
                            return@setMethodCallHandler
                        }
                        pendingOpenResult = result
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                            putExtra(
                                Intent.EXTRA_MIME_TYPES,
                                arrayOf(
                                    "application/json",
                                    "text/json",
                                    "text/plain",
                                    "application/octet-stream"
                                )
                            )
                        }
                        @Suppress("DEPRECATION")
                        startActivityForResult(intent, REQ_OPEN_DOCUMENT)
                    }
                    "shareText" -> {
                        val title = call.argument<String>("title") ?: "MOTO ODO"
                        val text = call.argument<String>("text") ?: ""
                        val sendIntent = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_SUBJECT, title)
                            putExtra(Intent.EXTRA_TEXT, text)
                        }
                        startActivity(Intent.createChooser(sendIntent, title))
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("TELEMETRY", e.message, null)
            }
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        when (requestCode) {
            4103 -> {
                pendingLocationResult?.success(resultCode == RESULT_OK)
                pendingLocationResult = null
            }
            REQ_SAVE_DOCUMENT -> {
                val callback = pendingSaveResult
                val payload = pendingSaveContent
                pendingSaveResult = null
                pendingSaveContent = null
                if (callback == null) return
                if (resultCode != Activity.RESULT_OK || data?.data == null) {
                    callback.success(mapOf("saved" to false, "cancelled" to true))
                    return
                }
                val uri = data.data!!
                try {
                    contentResolver.openOutputStream(uri, "wt")?.use { stream ->
                        stream.write((payload ?: "").toByteArray(Charsets.UTF_8))
                        stream.flush()
                    } ?: throw IllegalStateException("Tidak dapat membuka lokasi tujuan.")
                    callback.success(
                        mapOf(
                            "saved" to true,
                            "name" to resolveDisplayName(uri),
                            "uri" to uri.toString()
                        )
                    )
                } catch (e: Exception) {
                    callback.error("SAVE_FAILED", e.message ?: "Gagal menyimpan file.", null)
                }
            }
            REQ_OPEN_DOCUMENT -> {
                val callback = pendingOpenResult
                pendingOpenResult = null
                if (callback == null) return
                if (resultCode != Activity.RESULT_OK || data?.data == null) {
                    callback.success(mapOf("picked" to false, "cancelled" to true))
                    return
                }
                val uri = data.data!!
                try {
                    val content = contentResolver.openInputStream(uri)?.use { input ->
                        input.bufferedReader(Charsets.UTF_8).readText()
                    } ?: throw IllegalStateException("Tidak dapat membaca isi file.")
                    callback.success(
                        mapOf(
                            "picked" to true,
                            "name" to resolveDisplayName(uri),
                            "content" to content
                        )
                    )
                } catch (e: Exception) {
                    callback.error("OPEN_FAILED", e.message ?: "Gagal membaca file.", null)
                }
            }
        }
    }

    private fun resolveDisplayName(uri: Uri): String {
        return try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        if (idx >= 0) cursor.getString(idx) else null
                    } else {
                        null
                    }
                } ?: (uri.lastPathSegment ?: "backup.json")
        } catch (_: Exception) {
            uri.lastPathSegment ?: "backup.json"
        }
    }

    override fun onStart() {
        super.onStart()
        TelemetryService.uiVisible = true
    }

    override fun onStop() {
        TelemetryService.uiVisible = false
        super.onStop()
    }

    override fun onResume() {
        super.onResume()
        val prefs = getSharedPreferences("odo", 0)
        if ((prefs.contains("activeStart") || prefs.getBoolean("autoTracking", false)) &&
            ContextCompat.checkSelfPermission(
                this,
                android.Manifest.permission.ACCESS_FINE_LOCATION
            ) == android.content.pm.PackageManager.PERMISSION_GRANTED
        ) {
            ContextCompat.startForegroundService(
                this,
                Intent(this, TelemetryService::class.java)
            )
        }
        OdoWidgetUpdater.updateAllWidgets(this)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        pendingLocationResult?.success(false)
        pendingLocationResult = null
        TelemetryService.sink = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
