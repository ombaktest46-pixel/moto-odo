package com.motoodo.app

import android.app.Activity
import android.content.Intent
import android.net.Uri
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

    override fun onCreate(savedInstanceState: Bundle?) {
        installSplashScreen()
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        EventChannel(
            engine.dartExecutor.binaryMessenger,
            "com.motoodo.app/telemetry/events"
        ).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                TelemetryService.sink = events
            }

            override fun onCancel(arguments: Any?) {
                TelemetryService.sink = null
            }
        })

        MethodChannel(
            engine.dartExecutor.binaryMessenger,
            "com.motoodo.app/telemetry"
        ).setMethodCallHandler { call, result ->
            try {
                val prefs = getSharedPreferences("odo", 0)
                when (call.method) {
                    "start" -> {
                        ContextCompat.startForegroundService(
                            this,
                            Intent(this, TelemetryService::class.java)
                        )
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
                        startService(
                            Intent(this, TelemetryService::class.java).setAction("STOP")
                        )
                        result.success(null)
                    }
                    "reset" -> {
                        val key = call.argument<String>("trip") ?: "tripA"
                        require(key == "tripA" || key == "tripB")
                        prefs.edit().putFloat(key, 0f).apply()
                        result.success(null)
                    }
                    "calibrate" -> {
                        val km = call.argument<Number>("km")!!.toDouble()
                        require(km.isFinite() && km >= 0.0)
                        prefs.edit().putFloat("total", (km * 1000.0).toFloat()).apply()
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
                        prefs.edit().putString("history", historyJson).apply()
                        result.success(null)
                    }
                    "snapshot" -> {
                        result.success(
                            mapOf(
                                "total" to prefs.getFloat("total", 0f).toDouble(),
                                "tripA" to prefs.getFloat("tripA", 0f).toDouble(),
                                "tripB" to prefs.getFloat("tripB", 0f).toDouble(),
                                "history" to (prefs.getString("history", "[]") ?: "[]"),
                                "activeRoute" to (prefs.getString("activeRoute", "[]") ?: "[]"),
                                "running" to prefs.contains("activeStart")
                            )
                        )
                    }
                    "replaceData" -> {
                        val totalMeters = (call.argument<Number>("total")?.toDouble() ?: 0.0)
                            .coerceAtLeast(0.0)
                        val tripAMeters = (call.argument<Number>("tripA")?.toDouble() ?: 0.0)
                            .coerceAtLeast(0.0)
                        val tripBMeters = (call.argument<Number>("tripB")?.toDouble() ?: 0.0)
                            .coerceAtLeast(0.0)
                        val historyJson = call.argument<String>("history") ?: "[]"
                        startService(
                            Intent(this, TelemetryService::class.java).setAction("ABORT")
                        )
                        prefs.edit()
                            .putFloat("total", totalMeters.toFloat())
                            .putFloat("tripA", tripAMeters.toFloat())
                            .putFloat("tripB", tripBMeters.toFloat())
                            .putString("history", historyJson)
                            .remove("activeStart")
                            .remove("activeRoute")
                            .remove("activeDistance")
                            .remove("activeTop")
                            .apply()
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

    override fun onResume() {
        super.onResume()
        if (getSharedPreferences("odo", 0).contains("activeStart") &&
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
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        TelemetryService.sink = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
