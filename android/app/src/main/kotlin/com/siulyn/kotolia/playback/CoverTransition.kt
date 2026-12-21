package com.siulyn.kotolia.playback

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.MotionDurationScale
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.lerp
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInWindow
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.media3.common.Player
import com.siulyn.kotolia.library.CoverOrigin
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withTimeoutOrNull
import kotlin.math.roundToInt

/** Lay out the player immediately, then crossfade the whole screen once the cover settles. */
@Composable
internal fun CoverTransition(
    source: CoverOrigin?, player: Player, fullscreen: Boolean, finish: () -> Unit,
    content: @Composable (Modifier) -> Unit,
) {
    val travel = remember(player) { Animatable(0f) }
    val reveal = remember(player) { Animatable(0f) }
    var destination by remember { mutableStateOf(Rect.Zero) }
    var origin by remember { mutableStateOf(Offset.Zero) }
    var ready by remember(player) { mutableStateOf(false) }
    val image = source?.bitmap
    val active = image != null
    if (active) {
        DisposableEffect(player) {
            val listener = object : Player.Listener {
                override fun onRenderedFirstFrame() { ready = true }
            }
            player.addListener(listener)
            onDispose { player.removeListener(listener) }
        }
        LaunchedEffect(player, source) {
            if (coroutineContext[MotionDurationScale]?.scaleFactor == 0f) {
                finish()
                return@LaunchedEffect
            }
            withTimeoutOrNull(250) { snapshotFlow { destination }.first { !it.isEmpty } }
            if (!destination.isEmpty) {
                travel.animateTo(1f, tween(375, easing = CubicBezierEasing(.25f, .02f, .12f, 1f)))
                withTimeoutOrNull(240) { snapshotFlow { ready }.first { it } }
            }
            reveal.animateTo(1f, tween(225))
            finish()
        }
    }
    Box(Modifier.fillMaxSize().onGloballyPositioned { origin = it.positionInWindow() }) {
        if (active) {
            Box(Modifier.matchParentSize().graphicsLayer { alpha = (travel.value * 1.4f).coerceAtMost(1f) }
                .background(if (fullscreen) Color.Black else MaterialTheme.colorScheme.background))
        }
        Box(Modifier.fillMaxSize().graphicsLayer { alpha = if (active) (reveal.value * 1.7f).coerceAtMost(1f) else 1f }) {
            content(if (active) Modifier.onGloballyPositioned { destination = it.boundsInWindow() } else Modifier)
        }
        if (image != null) {
            val density = LocalDensity.current
            val target = if (destination.isEmpty) source.bounds else destination
            val frame = lerp(source.bounds, target, travel.value).translate(-origin)
            val radius = if (source.featured) 0f else 14f
            val corner = radius + ((if (fullscreen) 0f else 18f) - radius) * travel.value
            Box(Modifier.matchParentSize().pointerInput(Unit) {
                awaitPointerEventScope { while (true) awaitPointerEvent().changes.forEach { it.consume() } }
            }) {
                Image(image.asImageBitmap(), null, Modifier.wrapContentSize(Alignment.TopStart, unbounded = true)
                    .absoluteOffset { IntOffset(frame.left.roundToInt(), frame.top.roundToInt()) }
                    .requiredSize(with(density) { frame.width.toDp() }, with(density) { frame.height.toDp() })
                    .graphicsLayer { alpha = ((1f - reveal.value) * 1.6f).coerceAtMost(1f) }.clip(RoundedCornerShape(corner.dp)),
                    contentScale = ContentScale.Crop)
            }
        }
    }
}
