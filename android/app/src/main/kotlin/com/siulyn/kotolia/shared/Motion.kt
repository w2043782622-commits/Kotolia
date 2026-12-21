package com.siulyn.kotolia.shared

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.tween
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.unit.dp

// Compose honors the system animator duration scale, including disabled animations.
internal object Motion {
    const val Press = 110
    const val Emphasis = 210
    const val Page = 320
    val Settle = CubicBezierEasing(.2f, 0f, .1f, 1f)
}

// Lists can scroll behind the dock but their final row must clear it.
internal val LocalDockInset = staticCompositionLocalOf { 0.dp }

@Composable
internal fun <T> PageSlide(
    target: T, forward: (T, T) -> Boolean, content: @Composable (T) -> Unit,
) {
    AnimatedContent(
        targetState = target, modifier = Modifier.fillMaxSize().clipToBounds(),
        transitionSpec = {
            val sign = if (forward(initialState, targetState)) 1 else -1
            slideInHorizontally(tween(Motion.Page, easing = Motion.Settle)) { it * sign } togetherWith
                slideOutHorizontally(tween(Motion.Page, easing = Motion.Settle)) { -it * sign }
        },
        label = "Page slide",
    ) { page -> content(page) }
}
