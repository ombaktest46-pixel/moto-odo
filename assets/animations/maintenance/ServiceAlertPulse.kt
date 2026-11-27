package com.motoodo.design

import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier

@Composable
fun ServiceAlertPulse(
    urgent: Boolean,
    reduceMotion: Boolean,
    modifier: Modifier = Modifier
) {
    val baseColor = if (urgent) OdoTokens.Danger else OdoTokens.Warning
    if (reduceMotion) {
        Canvas(modifier) { drawCircle(baseColor) }
    } else {
        val transition = rememberInfiniteTransition(label = "service_pulse")
        val alpha by transition.animateFloat(
            initialValue = 0.35f,
            targetValue = 1f,
            animationSpec = infiniteRepeatable(tween(900), RepeatMode.Reverse),
            label = "pulse_alpha"
        )
        Canvas(modifier) { drawCircle(baseColor.copy(alpha = alpha)) }
    }
}
