package com.motoodo.design

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.unit.dp

@Composable
fun FuelLevelAnim(
    levelFraction: Float,
    reduceMotion: Boolean,
    modifier: Modifier = Modifier
) {
    val animated by animateFloatAsState(
        targetValue = levelFraction.coerceIn(0f, 1f),
        animationSpec = tween(if (reduceMotion) 0 else 400),
        label = "fuel_level"
    )
    val barColor = when {
        animated <= 0.2f -> OdoTokens.Danger
        animated <= 0.4f -> OdoTokens.Accent
        else -> OdoTokens.Active
    }
    Canvas(modifier = modifier) {
        val radius = CornerRadius(8.dp.toPx(), 8.dp.toPx())
        drawRoundRect(color = OdoTokens.Surface2, cornerRadius = radius)
        drawRoundRect(
            color = barColor,
            size = Size(size.width * animated, size.height),
            cornerRadius = radius
        )
    }
}
