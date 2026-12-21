package com.siulyn.kotolia.playback

import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateCentroid
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.input.pointer.changedToUp
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.unit.dp
import androidx.media3.common.Player
import kotlin.math.abs

private fun PlayerOptions.movePicture(player: Player, size: IntSize, focus: Offset, movement: Offset, scale: Float) {
    val video = player.videoSize
    val aspect = when (fit) {
        VideoFit.Fit -> if (video.height > 0) video.width * video.pixelWidthHeightRatio / video.height else 0f
        VideoFit.Widescreen -> 16f / 9
        VideoFit.Standard -> 4f / 3
        else -> 0f
    }
    transform(size, aspect, focus, movement, scale)
}

// Intercept the second finger before either a control or the seek gesture commits.
internal fun Modifier.picturePinch(
    player: Player, options: PlayerOptions, enabled: Boolean, onPinch: (Boolean) -> Unit,
): Modifier = if (!enabled || !options.fullscreen) this else fullscreenPinch(player, onPinch) { size, focus, movement, scale ->
    options.movePicture(player, size, focus, movement, scale)
}

internal fun Modifier.fullscreenPinch(
    key: Any, onPinch: (Boolean) -> Unit, change: (IntSize, Offset, Offset, Float) -> Unit,
): Modifier = pointerInput(key) {
    awaitEachGesture {
        awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
        var transforming = false
        try {
            do {
                val event = awaitPointerEvent(PointerEventPass.Initial)
                if (!transforming && event.changes.count { it.pressed } >= 2) {
                    transforming = true
                    onPinch(true)
                }
                if (transforming) {
                    val previous = event.calculateCentroid(useCurrent = false)
                    if (previous != Offset.Unspecified) {
                        val center = Offset(size.width / 2f, size.height / 2f)
                        change(size, previous - center, event.calculatePan(), event.calculateZoom())
                    }
                    event.changes.forEach { it.consume() }
                }
            } while (event.changes.any { it.pressed })
        } finally {
            if (transforming) onPinch(false)
        }
    }
}

@Composable
internal fun PlayerGestures(
    player: Player, options: PlayerOptions, enabled: Boolean, swipe: Boolean, playing: Boolean, holding: Boolean,
    hold: (Boolean) -> Unit, preview: (SeekPreview?) -> Unit,
    toggleControls: () -> Unit, togglePlay: () -> Unit, seek: (Long) -> Unit,
) {
    if (!enabled) return
    val isPlaying by rememberUpdatedState(playing)
    val isHolding by rememberUpdatedState(holding)
    val jump by rememberUpdatedState(seek)
    val play by rememberUpdatedState(togglePlay)
    val setHolding by rememberUpdatedState(hold)
    val showPreview by rememberUpdatedState(preview)
    val controls by rememberUpdatedState(toggleControls)
    Box(
        Modifier.fillMaxSize()
            .pointerInput(player) {
                detectTapGestures(
                    onPress = {
                        try { tryAwaitRelease() } finally { setHolding(false) }
                    },
                    onLongPress = { if (isPlaying) setHolding(true) },
                    onTap = { controls() },
                    onDoubleTap = { point ->
                        when {
                            point.x < size.width * .35f -> jump(player.currentPosition - 10000)
                            point.x > size.width * .65f -> jump(player.currentPosition + 10000)
                            else -> play()
                        }
                    },
                )
            }
            .pointerInput(player, swipe, options.fullscreen) {
                val edge = 24.dp.toPx()
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    val start = player.currentPosition
                    val duration = player.duration
                    val pan = options.fullscreen && options.zoom > 1f
                    if (!pan && (!swipe || !player.isCurrentMediaItemSeekable || duration <= 0L ||
                        down.position.x !in edge..(size.width - edge))) return@awaitEachGesture
                    var moving = false
                    var target: SeekPreview? = null
                    try {
                        while (true) {
                            val change = awaitPointerEvent().changes.singleOrNull() ?: break
                            if (change.id != down.id || change.isConsumed || isHolding) break
                            if (change.changedToUp()) {
                                target?.let { change.consume(); jump(it.target) }
                                break
                            }
                            val delta = change.position - down.position
                            if (pan) {
                                if (!moving && delta.getDistance() < viewConfiguration.touchSlop) continue
                                val movement = if (moving) change.position - change.previousPosition else delta
                                moving = true
                                change.consume()
                                options.movePicture(player, size, Offset.Zero, movement, 1f)
                                continue
                            }
                            if (target == null) {
                                if (delta.getDistance() < viewConfiguration.touchSlop) continue
                                if (abs(delta.x) <= abs(delta.y) * 1.25f) break
                            }
                            if (!change.pressed || !player.isCurrentMediaItemSeekable) break
                            change.consume()
                            target = SeekPreview.from(start, duration, delta.x / size.width)
                            showPreview(target)
                        }
                    } finally {
                        if (target != null) showPreview(null)
                    }
                }
            },
    )
}
