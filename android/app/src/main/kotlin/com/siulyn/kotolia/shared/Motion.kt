package com.siulyn.kotolia.shared

import androidx.compose.animation.*
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.interaction.InteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.unit.IntOffset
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

/** Tabs are peers. Fade between them, and reserve horizontal movement for going deeper. */
@Composable
internal fun TabFade(target: Int, content: @Composable (Int) -> Unit) {
    // The page that leaves stays whole beneath the one that appears, so nothing blinks through between them.
    val order = remember { floatArrayOf(0f) }
    AnimatedContent(target, Modifier.fillMaxSize(), transitionSpec = {
        fadeIn(tween(Motion.Emphasis)).togetherWith(ExitTransition.KeepUntilTransitionsFinished)
            .apply { targetContentZIndex = ++order[0] }
    }, label = "Tab") { Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background)) { content(it) } }
}

/** Covers give slightly under the finger so a tap is felt before the player opens. */
@Composable
internal fun Modifier.pressScale(source: InteractionSource, down: Float = .965f): Modifier {
    val pressed by source.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) down else 1f, spring(.7f, 700f), label = "Press")
    return graphicsLayer { scaleX = scale; scaleY = scale }
}

/**
 * Going deeper lays the next page over this one, and going back lifts it off again. Both stay opaque,
 * and the one underneath only moves back a little and darkens.
 */
@Composable
internal fun <T> PageSlide(
    target: T, forward: (T, T) -> Boolean, key: (T) -> Any? = { it }, content: @Composable (T) -> Unit,
) {
    val course = remember { intArrayOf(1) }
    AnimatedContent(
        targetState = target, modifier = Modifier.fillMaxSize().clipToBounds(),
        transitionSpec = {
            val deeper = forward(initialState, targetState)
            course[0] = if (deeper) 1 else -1
            val slide = tween<IntOffset>(Motion.Page, easing = Motion.Settle)
            slideInHorizontally(slide) { if (deeper) it else -it / 4 }
                .togetherWith(slideOutHorizontally(slide) { if (deeper) -it / 4 else it })
                .apply { targetContentZIndex = if (deeper) 1f else -1f }
        },
        label = "Page slide", contentKey = key,
    ) { page ->
        val away by transition.animateFloat({ tween(Motion.Page, easing = Motion.Settle) }, "Away") { if (it == EnterExitState.Visible) 0f else 1f }
        Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background).drawWithContent {
            drawContent()
            val arriving = transition.targetState == EnterExitState.Visible
            if (away > 0f && arriving != (course[0] > 0)) drawRect(Color.Black, alpha = .22f * away)
        }) { content(page) }
    }
}
