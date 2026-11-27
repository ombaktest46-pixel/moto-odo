package com.motoodo.design
import androidx.compose.animation.*
import androidx.compose.animation.core.tween
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
@Composable
fun <T> OdoPage(state: T, reduceMotion: Boolean, modifier: Modifier = Modifier, content: @Composable (T) -> Unit) {
    Crossfade(targetState = state, modifier = modifier, animationSpec = tween(if (reduceMotion) 0 else 220), label = "page") { content(it) }
}
