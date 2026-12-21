package com.siulyn.kotolia.playback

import android.view.LayoutInflater
import android.widget.FrameLayout
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.viewinterop.AndroidView
import androidx.media3.common.C
import androidx.media3.common.Player
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import com.siulyn.kotolia.R

@androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)
@Composable
internal fun PlayerVideo(player: Player, options: PlayerOptions, playing: Boolean, rate: Float, customCaptions: Boolean) {
    var audioSuspended by remember(player) { mutableStateOf(false) }
    LaunchedEffect(rate, player) {
        // Media3's audio clock caps playback at 8×. Use the video clock above that.
        if (rate > 8f && C.TRACK_TYPE_AUDIO !in player.trackSelectionParameters.disabledTrackTypes) {
            player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
                .setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, true).build()
            audioSuspended = true
        }
        player.setPlaybackSpeed(rate)
        if (rate <= 8f && audioSuspended) {
            player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
                .setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, false).build()
            audioSuspended = false
        }
    }
    LaunchedEffect(options.muted, player) { player.volume = if (options.muted) 0f else 1f }
    LaunchedEffect(options.mode, player, customCaptions) {
        player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
            .setTrackTypeDisabled(C.TRACK_TYPE_TEXT, customCaptions || options.mode == "hidden").build()
    }
    val frame = when (options.fit) {
        VideoFit.Widescreen -> Modifier.aspectRatio(16f / 9)
        VideoFit.Standard -> Modifier.aspectRatio(4f / 3)
        else -> Modifier.fillMaxSize()
    }
    // A texture keeps the video inside the same clipped transform as the Compose viewport.
    AndroidView(
        factory = { context ->
            LayoutInflater.from(context).inflate(R.layout.playback_video, FrameLayout(context), false) as PlayerView
        },
        update = {
            if (it.player !== player) it.player = player
            val texture = it.videoSurfaceView as? android.view.TextureView
            if (options.texture.get() !== texture) options.texture = java.lang.ref.WeakReference(texture)
            it.resizeMode = when (options.fit) {
                VideoFit.Fit -> AspectRatioFrameLayout.RESIZE_MODE_FIT
                VideoFit.Fill -> AspectRatioFrameLayout.RESIZE_MODE_ZOOM
                else -> AspectRatioFrameLayout.RESIZE_MODE_FILL
            }
            it.keepScreenOn = playing
        },
        onRelease = { it.player = null },
        modifier = frame.graphicsLayer {
            scaleX = options.zoom
            scaleY = options.zoom
            translationX = if (options.fullscreen) options.pan.x else 0f
            translationY = if (options.fullscreen) options.pan.y else 0f
        },
    )
}
