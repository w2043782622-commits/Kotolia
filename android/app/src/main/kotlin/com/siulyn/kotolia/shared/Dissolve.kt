package com.siulyn.kotolia.shared

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.layer.GraphicsLayer
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.rememberGraphicsLayer

/**
 * One view gives way to another of the same rank. The old picture stays on top of the finished new one and
 * fades, so nothing blinks through in between, however different the two are.
 */
internal class Dissolve(private val layer: GraphicsLayer) {
    private var before by mutableStateOf<ImageBitmap?>(null)
    private val alpha = Animatable(0f)

    suspend fun over(change: () -> Unit) {
        val picture = if (layer.size.width > 0 && layer.size.height > 0) runCatching { layer.toImageBitmap() }.getOrNull() else null
        if (picture != null) alpha.snapTo(1f)
        before = picture
        change()
        try {
            // The new view is laid out and drawn once before the old one starts to go.
            repeat(3) { withFrameNanos {} }
            alpha.animateTo(0f, tween(Motion.Page, easing = FastOutSlowInEasing))
        } finally { before = null }
    }

    fun modifier() = Modifier.drawWithContent {
        layer.record { this@drawWithContent.drawContent() }
        drawLayer(layer)
        before?.let { drawImage(it, alpha = alpha.value) }
    }
}

@Composable
internal fun rememberDissolve(): Dissolve {
    val layer = rememberGraphicsLayer()
    return remember(layer) { Dissolve(layer) }
}
