package com.motoodo.design
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
@Composable
fun SplashReveal(reduceMotion: Boolean, modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    val reveal = remember { Animatable(if (reduceMotion) 1f else 0f) }
    LaunchedEffect(reduceMotion) {
        if (reduceMotion) reveal.snapTo(1f) else reveal.animateTo(1f, tween(650))
    }
    Box(modifier.graphicsLayer { alpha = reveal.value; scaleX = .98f + .02f * reveal.value; scaleY = scaleX }) { content() }
}
