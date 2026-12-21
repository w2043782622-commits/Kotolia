package com.siulyn.kotolia.playback

import android.content.pm.ActivityInfo
import androidx.activity.compose.LocalActivity
import androidx.compose.runtime.*
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.media3.common.Player
import androidx.media3.common.VideoSize
import androidx.window.layout.FoldingFeature
import androidx.window.layout.WindowInfoTracker

@Composable
internal fun playerFold(): FoldingFeature? {
    val activity = LocalActivity.current ?: return null
    val info by remember(activity) {
        WindowInfoTracker.getOrCreate(activity).windowLayoutInfo(activity)
    }.collectAsState(null)
    return info?.displayFeatures?.filterIsInstance<FoldingFeature>()?.firstOrNull {
        it.isSeparating || it.occlusionType == FoldingFeature.OcclusionType.FULL
    }
}

internal data class PlayerPane(
    val width: Dp, val height: Dp, val panelLeft: Dp, val panelTop: Dp,
) {
    companion object {
        fun calculate(
            width: Dp, height: Dp, fullscreen: Boolean, fold: FoldingFeature?,
            origin: Offset, density: Density,
        ): PlayerPane {
            if (fold != null) with(density) {
                val hinge = fold.bounds
                if (fold.orientation == FoldingFeature.Orientation.VERTICAL) {
                    val left = (hinge.left - origin.x).toDp() - 6.dp
                    val right = (hinge.right - origin.x).toDp() + 6.dp
                    if (left >= 180.dp && width - right >= 180.dp)
                        return PlayerPane(left, height, right, 0.dp)
                } else {
                    val top = (hinge.top - origin.y).toDp() - 6.dp
                    val bottom = (hinge.bottom - origin.y).toDp() + 6.dp
                    if (top >= 120.dp && height - bottom >= 120.dp)
                        return PlayerPane(width, top, 0.dp, bottom)
                }
            }
            if (fullscreen) return PlayerPane(width, height, 0.dp, 0.dp)
            if (width >= 560.dp && width > height * 1.2f)
                return PlayerPane(width * .52f, height, width * .52f + 12.dp, 0.dp)
            val videoHeight = minOf(width * 9 / 16, 310.dp, height * .44f)
            return PlayerPane(width, videoHeight, 0.dp, videoHeight + 4.dp)
        }
    }
}

@Composable
internal fun ImmersiveSystemBars() {
    val activity = LocalActivity.current ?: return
    DisposableEffect(activity) {
        val window = activity.window
        val controller = WindowCompat.getInsetsController(window, window.decorView)
        val behavior = controller.systemBarsBehavior
        val bars = WindowInsetsCompat.Type.systemBars()
        val visible = ViewCompat.getRootWindowInsets(window.decorView)
        controller.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        controller.hide(bars)
        onDispose {
            controller.systemBarsBehavior = behavior
            if (visible?.isVisible(WindowInsetsCompat.Type.statusBars()) != false)
                controller.show(WindowInsetsCompat.Type.statusBars())
            if (visible?.isVisible(WindowInsetsCompat.Type.navigationBars()) != false)
                controller.show(WindowInsetsCompat.Type.navigationBars())
        }
    }
}

/** One fullscreen session owns system bars and orientation. The user lock wins over metadata. */
@Composable
internal fun FullscreenWindow(player: Player, options: PlayerOptions, folded: Boolean) {
    val activity = LocalActivity.current ?: return
    if (!options.fullscreen) return
    ImmersiveSystemBars()
    val original = remember(activity) { options.priorOrientation ?: activity.requestedOrientation }
    var shape by remember(player) { mutableStateOf(player.videoSize.shape()) }
    val multiWindow = remember(LocalConfiguration.current) { activity.isInMultiWindowMode }
    DisposableEffect(activity, player) {
        options.priorOrientation = original
        val listener = object : Player.Listener {
            override fun onVideoSizeChanged(videoSize: VideoSize) { shape = videoSize.shape() }
        }
        player.addListener(listener)
        onDispose {
            player.removeListener(listener)
            if (activity.requestedOrientation != original) activity.requestedOrientation = original
        }
    }
    LaunchedEffect(activity, shape, options.direction, options.rotationLocked, folded, multiWindow) {
        options.rotationAvailable = !folded && !multiWindow
        val direction = when {
            folded || multiWindow -> original
            options.rotationLocked -> ActivityInfo.SCREEN_ORIENTATION_LOCKED
            options.direction == ScreenDirection.System -> original
            options.direction == ScreenDirection.Landscape -> ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
            options.direction == ScreenDirection.Portrait -> ActivityInfo.SCREEN_ORIENTATION_SENSOR_PORTRAIT
            shape == VideoShape.Landscape -> ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
            shape == VideoShape.Portrait -> ActivityInfo.SCREEN_ORIENTATION_SENSOR_PORTRAIT
            else -> original
        }
        if (activity.requestedOrientation != direction) activity.requestedOrientation = direction
    }
}

private fun VideoSize.shape() = VideoShape.from(width, height, pixelWidthHeightRatio)
