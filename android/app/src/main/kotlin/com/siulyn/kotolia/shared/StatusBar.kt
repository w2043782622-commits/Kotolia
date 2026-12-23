package com.siulyn.kotolia.shared

import android.view.Window
import androidx.activity.compose.LocalActivity
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.remember
import androidx.core.view.WindowCompat

/**
 * The one place that colours the status icons. The theme and pages with a picture behind the clock both
 * have a say, and the root recomposes on every rotation, so neither may write to the window on its own.
 */
internal object StatusIcons {
    private var dark = true

    // Two pages overlap while one slides over the other, so the last picture to leave restores the icons.
    private val pictures = mutableSetOf<Any>()

    fun theme(window: Window, darkIcons: Boolean) {
        dark = darkIcons
        apply(window)
    }

    fun picture(window: Window, page: Any, shown: Boolean) {
        if (shown) pictures += page else pictures -= page
        apply(window)
    }

    private fun apply(window: Window) {
        WindowCompat.getInsetsController(window, window.decorView).isAppearanceLightStatusBars = dark && pictures.isEmpty()
    }
}

/** Status icons sit on the picture until the shelf reaches the top of the window. */
@Composable
internal fun StatusBarOnPicture(active: Boolean) {
    val window = LocalActivity.current?.window ?: return
    val page = remember { Any() }
    DisposableEffect(active) {
        StatusIcons.picture(window, page, active)
        onDispose { StatusIcons.picture(window, page, false) }
    }
}
