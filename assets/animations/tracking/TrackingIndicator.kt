package com.motoodo.design
import androidx.compose.animation.core.*
import androidx.compose.foundation.Canvas
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
@Composable
fun TrackingIndicator(active: Boolean, reduceMotion: Boolean, modifier: Modifier = Modifier) {
    if (!active || reduceMotion) {
        Canvas(modifier) { drawCircle(if (active) Color(0xFF49CDA5) else Color(0xFF708781)) }
    } else {
        val transition = rememberInfiniteTransition(label = "tracking")
        val alpha by transition.animateFloat(.45f, 1f, infiniteRepeatable(tween(1200), RepeatMode.Reverse), label = "alpha")
        Canvas(modifier) { drawCircle(Color(0xFF49CDA5).copy(alpha = alpha)) }
    }
}
