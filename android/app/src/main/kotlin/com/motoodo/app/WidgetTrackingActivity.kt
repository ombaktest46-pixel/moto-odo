package com.motoodo.app

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import android.widget.Toast
import androidx.core.content.ContextCompat
import com.google.android.gms.common.api.ResolvableApiException
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.LocationSettingsRequest
import com.google.android.gms.location.Priority

/** Visible user-initiated entry point for starting tracking from the launcher. */
class WidgetTrackingActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState != null) return
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION), 1)
        } else {
            checkLocation()
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != 1) return
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED) {
            checkLocation()
        } else {
            Toast.makeText(this, "Izin Lokasi presisi diperlukan untuk Auto Track", Toast.LENGTH_LONG).show()
            finish()
        }
    }

    private fun checkLocation() {
        val request = LocationSettingsRequest.Builder()
            .addLocationRequest(LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, 5000L).build())
            .setAlwaysShow(true).build()
        LocationServices.getSettingsClient(this).checkLocationSettings(request)
            .addOnSuccessListener { startTracking() }
            .addOnFailureListener { error ->
                if (error is ResolvableApiException) {
                    try {
                        error.startResolutionForResult(this, 2)
                    } catch (_: Exception) {
                        finish()
                    }
                } else {
                    Toast.makeText(this, "Aktifkan lokasi dari pengaturan HP lalu coba lagi", Toast.LENGTH_LONG).show()
                    finish()
                }
            }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != 2) return
        if (resultCode == RESULT_OK) startTracking() else finish()
    }

    private fun startTracking() {
        if (isFinishing || isDestroyed) return
        try {
            OdoWidgetUpdater.setAutoTracking(this, true)
            getSharedPreferences("odo", 0).edit().putBoolean("widgetChangedAutoTracking", true).apply()
        } catch (_: RuntimeException) {
            getSharedPreferences("odo", 0).edit().putBoolean("autoTracking", false).apply()
            Toast.makeText(this, "Pelacakan belum dapat dimulai. Periksa izin lokasi.", Toast.LENGTH_LONG).show()
        }
        OdoWidgetUpdater.updateAllWidgets(this)
        finish()
    }
}
