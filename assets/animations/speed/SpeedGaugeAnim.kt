package com.motoodo.design

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.unit.dp

@Composable
fun SpeedGaugeAnim(
    speedKmh: Float,
    maxSpeedKmh: Float = 120f,
    reduceMotion: Boolean = false,
    modifier: Modifier = Modifier
) {
    val fraction = (speedKmh / maxSpeedKmh).coerceIn(0f, 1f)
    val sweep by animateFloatAsState(
        targetValue = fraction * 240f,
        animationSpec = tween(if (reduceMotion) 0 else 280),
        label = "speed_sweep"
    )
    val activeColor = if (fraction > 0.75f) OdoTokens.Accent else OdoTokens.Active

    Canvas(modifier = modifier) {
        val stroke = Stroke(width = 10.dp.toPx(), cap = StrokeCap.Round)
        drawArc(
            color = OdoTokens.Surface2,
            startAngle = 150f,
            sweepAngle = 240f,
            useCenter = false,
            style = stroke
        )
        drawArc(
            color = activeColor,
            startAngle = 150f,
            sweepAngle = sweep,
            useCenter = false,
            style = stroke
        )
    }
}
