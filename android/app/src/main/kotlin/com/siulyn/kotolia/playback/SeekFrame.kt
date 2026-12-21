package com.siulyn.kotolia.playback

import android.view.LayoutInflater
import android.widget.FrameLayout
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Movie
import androidx.compose.material3.Icon
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.media3.common.C
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.SeekParameters
import androidx.media3.ui.PlayerView
import com.siulyn.kotolia.R
import com.siulyn.kotolia.shared.Motion
import kotlinx.coroutines.delay

// A paused frame reader uses only a local asset or the active loopback cache.
// Never move the primary player's playhead before the gesture commits.
@androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)
@Composable
internal fun SeekFrame(session: PlaybackSession, options: PlayerOptions, target: Long) {
    if (session.online && !session.loopback) return
    val item = session.player.currentMediaItem ?: return
    val context = LocalContext.current
    val latest by rememberUpdatedState(target)
    var ready by remember(item) { mutableStateOf(false) }
    // Sample the displayed frame once per gesture. Never read the texture on every move.
    val origin = remember(item) {
        val texture = options.texture.get()
        if (texture == null || !texture.isAvailable || texture.width <= 0 || texture.height <= 0) null
        else {
            val scale = minOf(264f / texture.width, 148f / texture.height)
            runCatching {
                texture.getBitmap((texture.width * scale).toInt().coerceAtLeast(1),
                    (texture.height * scale).toInt().coerceAtLeast(1))?.asImageBitmap()
            }.getOrNull()
        }
    }
    val reader = remember(item) {
        val control = DefaultLoadControl.Builder()
            .setBufferDurationsMs(250, 1000, 100, 200)
            .setTargetBufferBytes(2 shl 20)
            .setPrioritizeTimeOverSizeThresholds(false)
            .build()
        ExoPlayer.Builder(context).setLoadControl(control).build().apply {
            volume = 0f
            playWhenReady = false
            trackSelectionParameters = trackSelectionParameters.buildUpon()
                .setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, true)
                .setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true)
                .setMaxVideoSize(320, 180).build()
            setSeekParameters(SeekParameters.CLOSEST_SYNC)
            addListener(object : Player.Listener {
                override fun onRenderedFirstFrame() { ready = true }
                override fun onPlayerError(error: PlaybackException) { ready = false }
            })
            setMediaItem(item, target)
            prepare()
        }
    }
    DisposableEffect(reader) { onDispose { reader.release() } }
    LaunchedEffect(reader) {
        var previous = target / 500
        // Let the first seek render before coalescing moves to the latest destination.
        snapshotFlow { if (ready) latest / 500 else previous }.collect { bucket ->
            if (previous != bucket) {
                reader.seekTo(latest)
                previous = bucket
                delay(150)
            }
        }
    }
    val opacity by animateFloatAsState(if (ready) 1f else 0f, tween(Motion.Press), label = "Seek frame")
    Box(Modifier.padding(bottom = 4.dp).size(132.dp, 74.dp)
        .clip(RoundedCornerShape(9.dp)).background(Color.Black), contentAlignment = Alignment.Center) {
        if (origin != null) Image(origin, null, Modifier.matchParentSize(), alpha = .62f)
        else Icon(Icons.Rounded.Movie, null, tint = Color.White.copy(alpha = .45f))
        AndroidView(
            factory = { host ->
                LayoutInflater.from(host).inflate(R.layout.playback_video, FrameLayout(host), false) as PlayerView
            },
            update = { if (it.player !== reader) it.player = reader },
            onRelease = { it.player = null },
            modifier = Modifier.matchParentSize().graphicsLayer { alpha = opacity }.background(Color.Black),
        )
    }
}
