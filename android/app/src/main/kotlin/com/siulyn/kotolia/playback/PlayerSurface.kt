package com.siulyn.kotolia.playback

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalAccessibilityManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.media3.common.Player
import com.siulyn.kotolia.R
import com.siulyn.kotolia.shared.clock
import com.siulyn.kotolia.shared.speedLabel
import kotlinx.coroutines.delay
import kotlin.math.abs
import kotlin.math.roundToInt

@Composable
internal fun PlayerSurface(
    session: PlaybackSession, options: PlayerOptions, captions: List<CaptionPart>, pictures: List<com.siulyn.kotolia.core.RowData>,
    hasSubtitles: Boolean, status: String, modifier: Modifier, onBack: () -> Unit, onCaptions: () -> Unit,
) {
    val player = session.player
    var controls by remember { mutableStateOf(true) }
    var playing by remember(player) { mutableStateOf(player.playWhenReady) }
    var interaction by remember { mutableIntStateOf(0) }
    var pinching by remember { mutableStateOf(false) }
    var holding by remember { mutableStateOf(false) }
    var preview by remember { mutableStateOf<SeekPreview?>(null) }
    var sliding by remember { mutableStateOf(false) }
    val rate = if (holding && playing) options.holdSpeed else options.speed
    val available = !options.drawer && !options.adjusting
    val visible = options.adjustment == null && available && controls && !pinching && !holding && preview == null

    fun interact() { controls = true; interaction++ }
    fun seek(ms: Long) {
        if (player.isCurrentMediaItemSeekable && player.duration > 0)
            player.seekTo(ms.coerceIn(0L, player.duration))
        interact()
    }
    fun togglePlay() {
        if (player.playbackState == Player.STATE_ENDED) player.seekToDefaultPosition()
        if (playing) player.pause() else player.play()
        interact()
    }
    DisposableEffect(player) {
        val listener = object : Player.Listener {
            override fun onEvents(player: Player, events: Player.Events) {
                playing = player.playWhenReady && player.playbackState != Player.STATE_ENDED
                if (!playing) { controls = true; holding = false }
            }
        }
        player.addListener(listener)
        onDispose { player.removeListener(listener) }
    }
    val accessibility = LocalAccessibilityManager.current
    LaunchedEffect(visible, playing, interaction, sliding, accessibility) {
        if (visible && playing && !sliding) {
            delay(accessibility?.calculateRecommendedTimeoutMillis(3200L, true, true, true) ?: 3200L)
            controls = false
        }
    }
    LaunchedEffect(player, options.fit) { options.pan = Offset.Zero }
    val back = stringResource(R.string.back_10_seconds)
    val forward = stringResource(R.string.forward_10_seconds)
    Box(
        modifier.background(Color.Black).clipToBounds().testTag("player.surface")
            .onSizeChanged { options.pan = Offset.Zero }
            .picturePinch(player, options, available) {
                pinching = it
                if (it) { holding = false; preview = null }
            }
            .semantics {
                if (available && session.seekable) customActions = listOf(
                    CustomAccessibilityAction(back) { seek(player.currentPosition - 10000); true },
                    CustomAccessibilityAction(forward) { seek(player.currentPosition + 10000); true },
                )
            },
        contentAlignment = Alignment.Center,
    ) {
        PlayerVideo(player, options, playing, rate, hasSubtitles)
        val target = preview
        // It stays mounted while invisible, so keep it below everything that can be touched.
        Box(Modifier.align(Alignment.Center).offset(y = (-14).dp).graphicsLayer {
            alpha = if (target != null && available) 1f else 0f
        }) { SeekFrame(session, target?.target) }
        PlayerGestures(
            player, options, available, options.swipeToSeek, playing, holding,
            { holding = it }, { preview = it }, { controls = !controls }, ::togglePlay, ::seek,
        )
        AnimatedVisibility(visible, Modifier.matchParentSize(), enter = fadeIn(tween(180)), exit = fadeOut(tween(260))) {
            Box(Modifier.fillMaxSize().background(
                Brush.verticalGradient(listOf(Color.Black.copy(.7f), Color.Transparent, Color.Black.copy(.76f)))))
        }
        if (preview == null) {
            // In the small window the controls need this space, and the script below shows the same line.
            if (pictures.isEmpty()) { if (options.fullscreen || !visible) SubtitleOverlay(options, captions, visible, status.isNotEmpty()) }
            else if (options.mode != "hidden") com.siulyn.kotolia.subtitles.PictureOverlay(pictures, session.position)
        }
        AnimatedVisibility(visible, Modifier.matchParentSize(), enter = fadeIn(tween(180)), exit = fadeOut(tween(220))) {
            PlayerControls(session, options, status, playing, hasSubtitles, onBack, onCaptions, ::togglePlay, ::seek, ::interact) { sliding = it }
        }
        if (available && options.fullscreen) {
            ZoomFeedback((options.zoom * 100).roundToInt(), pinching, Modifier.align(Alignment.TopCenter))
        }
        options.adjustment?.let { (light, level) ->
            LevelFeedback(light, level, Modifier.align(Alignment.TopCenter))
        }
        if (available && (holding || target != null)) {
            val message = if (target == null) speedLabel(rate) + "  " +
                stringResource(if (rate > 1f) R.string.fast_forwarding else R.string.playing)
            else clock(target.target) + "   " + (if (target.delta < 0) "−" else "+") + clock(abs(target.delta))
            Column(
                Modifier.align(if (holding) Alignment.TopCenter else Alignment.Center)
                    .offset(y = if (target == null) 0.dp else 44.dp)
                    .padding(6.dp).background(Color.Black.copy(.82f), RoundedCornerShape(14.dp))
                    .padding(horizontal = 10.dp, vertical = 6.dp).testTag("player.preview"),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Text(message, color = Color.White, style = MaterialTheme.typography.labelLarge)
            }
        }
    }
}

/** Brightness and volume read the same in the player and over a web page. */
@Composable
internal fun LevelFeedback(light: Boolean, level: Float, modifier: Modifier) {
    val label = stringResource(if (light) R.string.brightness else R.string.volume)
    Text("$label  " + (level * 100).roundToInt() + "%",
        modifier.padding(top = 12.dp)
            .background(Color.Black.copy(.7f), RoundedCornerShape(24.dp)).padding(horizontal = 14.dp, vertical = 7.dp),
        color = Color.White, style = MaterialTheme.typography.labelLarge)
}

@Composable
internal fun ZoomFeedback(percent: Int, pinching: Boolean, modifier: Modifier) {
    AnimatedVisibility(visible = pinching, modifier = modifier.padding(top = 60.dp),
        enter = fadeIn(tween(65)), exit = fadeOut(tween(150, delayMillis = 580))) {
        Text("$percent%", color = Color.White, style = MaterialTheme.typography.labelLarge,
            modifier = Modifier.background(Color.Black.copy(.72f), RoundedCornerShape(20.dp))
                .border(1.dp, Color.White.copy(.22f), RoundedCornerShape(20.dp))
                .padding(horizontal = 15.dp, vertical = 7.dp).testTag("player.zoomFeedback"))
    }
}
