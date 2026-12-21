package com.siulyn.kotolia.browser

import android.content.pm.ActivityInfo
import androidx.activity.compose.LocalActivity
import androidx.compose.runtime.*
import androidx.compose.ui.platform.LocalConfiguration
import com.siulyn.kotolia.playback.*

@Composable
internal fun WebOrientation(media: WebMedia) {
    val activity = LocalActivity.current ?: return
    val rotation = media.rotation
    val choice = ScreenDirection.fromId(rotation?.optString("direction")) ?: ScreenDirection.System
    val locked = rotation?.optInt("locked") == 1
    val original = remember(activity) { activity.requestedOrientation }
    val available = playerFold() == null && !remember(LocalConfiguration.current) { activity.isInMultiWindowMode }
    val shape = VideoShape.from(media.info.optInt("videoWidth"), media.info.optInt("videoHeight"), 1f)
    DisposableEffect(activity) {
        onDispose { media.rotationAvailable = true; activity.requestedOrientation = original }
    }
    LaunchedEffect(available, shape, choice, locked) {
        val direction = when {
            !available -> original
            locked -> ActivityInfo.SCREEN_ORIENTATION_LOCKED
            choice == ScreenDirection.System -> original
            choice == ScreenDirection.Landscape -> ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
            choice == ScreenDirection.Portrait -> ActivityInfo.SCREEN_ORIENTATION_SENSOR_PORTRAIT
            shape == VideoShape.Landscape -> ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
            shape == VideoShape.Portrait -> ActivityInfo.SCREEN_ORIENTATION_SENSOR_PORTRAIT
            else -> original
        }
        if (activity.requestedOrientation != direction) activity.requestedOrientation = direction
    }
    SideEffect { media.rotationAvailable = available }
}
