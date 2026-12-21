package com.siulyn.kotolia.playback

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.unit.IntSize
import kotlin.math.roundToLong

internal data class SeekPreview(val target: Long, val delta: Long) {
    companion object {
        fun from(start: Long, duration: Long, dragFraction: Float): SeekPreview? {
            if (duration <= 0 || !dragFraction.isFinite()) return null
            val origin = start.coerceIn(0, duration)
            val span = (duration / 3).coerceIn(10_000L, 120_000L).coerceAtMost(duration)
            val delta = (dragFraction.coerceIn(-1f, 1f) * span).roundToLong()
            val target = origin + delta.coerceIn(-origin, duration - origin)
            return SeekPreview(target, target - origin)
        }
    }
}

internal enum class VideoShape {
    Landscape, Portrait, Square;

    companion object {
        fun from(width: Int, height: Int, pixelRatio: Float): VideoShape {
            if (width <= 0 || height <= 0 || !pixelRatio.isFinite() || pixelRatio <= 0) return Square
            val ratio = width * pixelRatio / height
            return when {
                ratio > 1.05f -> Landscape
                ratio < .95f -> Portrait
                else -> Square
            }
        }
    }
}

/** Stored in fractions of the usable player area, independent of density, controls and rotation. */
internal data class SubtitleBox(
    val x: Float = .04f, val y: Float = .54f, val width: Float = .92f, val height: Float = .42f,
) {
    fun constrained(minWidth: Float, minHeight: Float): SubtitleBox {
        if (!x.isFinite() || !y.isFinite() || !width.isFinite() || !height.isFinite())
            return SubtitleBox().constrained(minWidth, minHeight)
        val w = width.coerceIn(minWidth.coerceIn(.25f, 1f), 1f)
        val h = height.coerceIn(minHeight.coerceIn(.12f, 1f), 1f)
        return SubtitleBox(x.coerceIn(0f, 1f - w), y.coerceIn(0f, 1f - h), w, h)
    }

    fun moved(dx: Float, dy: Float) = copy(x = x + dx, y = y + dy)
    // Keep the opposite corner fixed when the bottom-right grip reaches an edge.
    fun resized(dw: Float, dh: Float) =
        copy(width = (width + dw).coerceAtMost(1f - x), height = (height + dh).coerceAtMost(1f - y))
}

/** Coordinates are relative to the viewport center. Letterboxed axes stay centered. */
internal fun pictureOffset(
    previous: Offset, focus: Offset, movement: Offset, factor: Float, zoom: Float,
    viewport: IntSize, aspect: Float,
): Offset {
    val width = viewport.width.toFloat()
    val height = viewport.height.toFloat()
    val fit = aspect > 0f && aspect.isFinite()
    val pictureWidth = if (fit) minOf(width, height * aspect) else width
    val pictureHeight = if (fit) minOf(height, width / aspect) else height
    val limitX = ((pictureWidth * zoom - width) / 2).coerceAtLeast(0f)
    val limitY = ((pictureHeight * zoom - height) / 2).coerceAtLeast(0f)
    val target = previous * factor + focus * (1f - factor) + movement
    return Offset(
        if (limitX > 0f) target.x.coerceIn(-limitX, limitX) else 0f,
        if (limitY > 0f) target.y.coerceIn(-limitY, limitY) else 0f,
    )
}
