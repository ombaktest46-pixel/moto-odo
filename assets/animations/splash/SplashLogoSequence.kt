package com.motoodo.design

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.height
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay

@Composable
fun SplashLogoSequence(
    reduceMotion: Boolean,
    logo: @Composable () -> Unit,
    wordmark: @Composable () -> Unit,
    modifier: Modifier = Modifier
) {
    val logoAnim = remember { Animatable(if (reduceMotion) 1f else 0f) }
    val textAnim = remember { Animatable(if (reduceMotion) 1f else 0f) }

    LaunchedEffect(reduceMotion) {
        if (reduceMotion) {
            logoAnim.snapTo(1f)
            textAnim.snapTo(1f)
        } else {
            logoAnim.animateTo(1f, tween(420, easing = FastOutSlowInEasing))
            delay(80)
            textAnim.animateTo(1f, tween(300, easing = FastOutSlowInEasing))
        }
    }

    Column(modifier = modifier, horizontalAlignment = Alignment.CenterHorizontally) {
        androidx.compose.foundation.layout.Box(
            Modifier.graphicsLayer {
                alpha = logoAnim.value
                scaleX = 0.92f + 0.08f * logoAnim.value
                scaleY = scaleX
            }
        ) { logo() }
        Spacer(Modifier.height(16.dp))
        androidx.compose.foundation.layout.Box(
            Modifier.graphicsLayer {
                alpha = textAnim.value
                translationY = (1f - textAnim.value) * 12f
            }
        ) { wordmark() }
    }
}
