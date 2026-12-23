package com.siulyn.kotolia.playback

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
import com.siulyn.kotolia.R
import android.view.TextureView
import kotlinx.coroutines.delay

// A paused frame reader uses only a local asset or the active loopback cache.
// Never move the primary player's playhead before the gesture commits.
@androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)
@Composable
internal fun SeekFrame(session: PlaybackSession, target: Long?) {
    if (session.online && !session.loopback) return
    val item = session.player.currentMediaItem ?: return
    val context = LocalContext.current
    var reader by remember(session) { mutableStateOf<ExoPlayer?>(null) }
    var ready by remember(session) { mutableStateOf(false) }
    val latest by rememberUpdatedState(target)
    fun releaseReader() {
        val old = reader
        reader = null
        ready = false
        old?.release()
    }
    DisposableEffect(session) { onDispose { releaseReader() } }
    // Keep the view mounted between gestures. Short flicks only need the time label.
    LaunchedEffect(session, target != null) {
        if (target == null) {
            delay(1800)
            releaseReader()
            return@LaunchedEffect
        }
        delay(120)
        val start = latest ?: return@LaunchedEffect
        val runtime = Runtime.getRuntime()
        val headroom = runtime.maxMemory() - runtime.totalMemory() + runtime.freeMemory()
        if (headroom < 40L shl 20) {
            releaseReader()
            return@LaunchedEffect
        }
        val preview = reader ?: run {
            val control = DefaultLoadControl.Builder()
                .setBufferDurationsMs(250, 1000, 100, 200)
                .setTargetBufferBytes(2 shl 20)
                .setPrioritizeTimeOverSizeThresholds(false).build()
            ExoPlayer.Builder(context.applicationContext).setLoadControl(control).build().also { player ->
                reader = player
                player.volume = 0f
                player.playWhenReady = false
                player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
                    .setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, true)
                    .setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true)
                    .setMaxVideoSize(320, 180).build()
                player.setSeekParameters(SeekParameters.CLOSEST_SYNC)
                player.addListener(object : Player.Listener {
                    override fun onRenderedFirstFrame() { if (reader === player) ready = true }
                    override fun onPlayerError(error: PlaybackException) {
                        if (reader === player) releaseReader()
                    }
                })
                player.setMediaItem(item, start)
                player.prepare()
            }
        }
        var previous = -1L
        snapshotFlow { latest }.collect { value ->
            if (preview === reader && value != null && value / 500 != previous) {
                previous = value / 500
                preview.seekTo(value)
                delay(180)
            }
        }
    }
    val preview = reader
    Box(Modifier.padding(bottom = 4.dp).size(132.dp, 74.dp)
        .clip(RoundedCornerShape(9.dp)).background(Color.Black), contentAlignment = Alignment.Center) {
        if (!ready) Icon(Icons.Rounded.Movie, null, Modifier.size(32.dp), tint = Color.White.copy(.45f))
        AndroidView(
            factory = { TextureView(it) },
            update = { view ->
                if (view.tag !== preview) {
                    view.tag = preview
                    preview?.setVideoTextureView(view)
                }
            },
            onRelease = { it.tag = null },
            modifier = Modifier.matchParentSize().graphicsLayer { alpha = if (ready) 1f else 0f },
        )
    }
}
