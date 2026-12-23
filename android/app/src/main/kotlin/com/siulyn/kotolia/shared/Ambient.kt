package com.siulyn.kotolia.shared

import android.graphics.Bitmap
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.luminance
import androidx.core.graphics.scale

/** The light a film throws into the room. Pages tint themselves with [glow] and scrims use [shade]. */
internal data class Ambient(val glow: Color, val shade: Color) {
    companion object {
        val Default = Ambient(Color(0xFF68B8F8), Color(0xFF06182E))
    }
}

internal fun mix(a: Ambient, b: Ambient, amount: Float) =
    Ambient(lerp(a.glow, b.glow, amount), lerp(a.shade, b.shade, amount))

/** Saturated pixels outweigh mattes and paper white. The shade is always dark enough for white text. */
internal fun Bitmap.ambient(): Ambient {
    val small = scale(16, 16)
    var r = 0f
    var g = 0f
    var b = 0f
    var total = 0f
    for (y in 0 until 16) for (x in 0 until 16) {
        val pixel = small.getPixel(x, y)
        val red = (pixel shr 16 and 255) / 255f
        val green = (pixel shr 8 and 255) / 255f
        val blue = (pixel and 255) / 255f
        val high = maxOf(red, green, blue)
        val weight = .02f + (high - minOf(red, green, blue)) * high
        r += red * weight
        g += green * weight
        b += blue * weight
        total += weight
    }
    val average = Color(r / total, g / total, b / total)
    val peak = maxOf(average.red, average.green, average.blue).coerceAtLeast(.05f)
    val glow = Color(average.red / peak * .92f, average.green / peak * .92f, average.blue / peak * .92f)
    // Relative luminance below .03 keeps white body text above 12:1.
    var shade = lerp(glow, Color.Black, .62f)
    while (shade.luminance() > .03f) shade = lerp(shade, Color.Black, .2f)
    return Ambient(glow, shade)
}

@Composable
internal fun Ambient.page(): Color {
    val base = MaterialTheme.colorScheme.background
    return lerp(base, glow, if (base.luminance() < .5f) .10f else .13f)
}
