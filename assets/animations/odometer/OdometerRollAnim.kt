package com.motoodo.design

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.TextStyle
import java.text.NumberFormat
import java.util.Locale

@Composable
fun OdometerRollAnim(
    targetKm: Float,
    reduceMotion: Boolean,
    style: TextStyle = OdoTypography.displayMedium,
    modifier: Modifier = Modifier
) {
    val animatedKm by animateFloatAsState(
        targetValue = targetKm,
        animationSpec = tween(durationMillis = if (reduceMotion) 0 else 450),
        label = "odometer_km"
    )
    val formatter = NumberFormat.getNumberInstance(Locale("id", "ID")).apply {
        minimumFractionDigits = 1
        maximumFractionDigits = 1
    }
    Text(
        text = "${formatter.format(animatedKm)} km",
        style = style,
        color = OdoTokens.Text,
        modifier = modifier
    )
}
