package com.motoodo.app

import android.content.Intent
import android.os.Bundle
import android.view.WindowManager
import androidx.core.content.ContextCompat
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        installSplashScreen()
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        EventChannel(engine.dartExecutor.binaryMessenger, "com.motoodo.app/telemetry/events").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) { TelemetryService.sink = events }
            override fun onCancel(arguments: Any?) { TelemetryService.sink = null }
        })
        MethodChannel(engine.dartExecutor.binaryMessenger, "com.motoodo.app/telemetry").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "start" -> ContextCompat.startForegroundService(this, Intent(this, TelemetryService::class.java))
                    "stop" -> startService(Intent(this, TelemetryService::class.java).setAction("STOP"))
                    "reset" -> {
                        val key = call.argument<String>("trip") ?: "tripA"
                        require(key == "tripA" || key == "tripB")
                        getSharedPreferences("odo", 0).edit().putFloat(key, 0f).apply()
                    }
                    "calibrate" -> {
                        val km = call.argument<Number>("km")!!.toDouble()
                        require(km.isFinite() && km >= 0)
                        getSharedPreferences("odo", 0).edit().putFloat("total", (km * 1000).toFloat()).apply()
                    }
                    "screen" -> if (call.argument<Boolean>("enabled") == true) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    "history" -> { result.success(getSharedPreferences("odo", 0).getString("history", "[]")); return@setMethodCallHandler }
                    else -> { result.notImplemented(); return@setMethodCallHandler }
                }
                result.success(null)
            } catch (e: Exception) { result.error("TELEMETRY", e.message, null) }
        }
    }
    override fun onResume() {
        super.onResume()
        if (getSharedPreferences("odo", 0).contains("activeStart") &&
            ContextCompat.checkSelfPermission(this, android.Manifest.permission.ACCESS_FINE_LOCATION) == android.content.pm.PackageManager.PERMISSION_GRANTED) {
            ContextCompat.startForegroundService(this, Intent(this, TelemetryService::class.java))
        }
    }
    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        TelemetryService.sink = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
