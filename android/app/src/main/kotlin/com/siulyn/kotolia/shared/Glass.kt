package com.siulyn.kotolia.shared

import android.graphics.RenderEffect
import android.graphics.RuntimeShader
import android.graphics.Shader
import android.os.Build
import androidx.annotation.RequiresApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.asComposeRenderEffect
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.layer.GraphicsLayer
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.rememberGraphicsLayer
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionOnScreen
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp

/** A recording of the page, so controls floating over it can show it through glass. */
internal class Backdrop(val layer: GraphicsLayer) {
    var origin by mutableStateOf(Offset.Zero)
}

/** The page behind floating controls. Null inside the page itself, where drawing it would recurse. */
internal val LocalBackdrop = staticCompositionLocalOf<Backdrop?> { null }

/** The page behind menus, which open in their own window. Null over web views, video and other dialogs. */
internal val LocalPageBackdrop = staticCompositionLocalOf<Backdrop?> { null }

@Composable
internal fun rememberBackdrop(): Backdrop? {
    val layer = rememberGraphicsLayer()
    return remember(layer) { if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) Backdrop(layer) else null }
}

internal fun Modifier.backdropSource(source: Backdrop?): Modifier = if (source == null) this else
    onGloballyPositioned { source.origin = it.positionOnScreen() }.drawWithContent {
        source.layer.record { this@drawWithContent.drawContent() }
        drawLayer(source.layer)
    }

// Light bends where the glass curves down at its rim, and passes straight through the flat middle.
private const val lens = """
uniform shader content;
uniform float2 size;
uniform float radius;
uniform float rim;
float edge(float2 p) {
    float2 q = abs(p) - size * .5 + radius;
    return length(max(q, 0.)) + min(max(q.x, q.y), 0.) - radius;
}
half4 main(float2 at) {
    float2 p = at - size * .5;
    float t = clamp(1. + edge(p) / rim, 0., 1.);
    if (t <= 0.) return content.eval(at);
    float2 slope = float2(edge(p + float2(1, 0)) - edge(p - float2(1, 0)), edge(p + float2(0, 1)) - edge(p - float2(0, 1)));
    float bend = 1. - sqrt(1. - t * t);
    return content.eval(at - slope * .5 * bend * rim * 1.7);
}
"""

@RequiresApi(Build.VERSION_CODES.S)
private fun glassEffect(size: IntSize, radius: Float, rim: Float, blur: Float): androidx.compose.ui.graphics.RenderEffect {
    val frost = RenderEffect.createBlurEffect(blur, blur, Shader.TileMode.CLAMP)
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return frost.asComposeRenderEffect()
    val shader = RuntimeShader(lens).apply {
        setFloatUniform("size", size.width.toFloat(), size.height.toFloat())
        setFloatUniform("radius", minOf(radius, size.width / 2f, size.height / 2f))
        setFloatUniform("rim", rim)
    }
    return RenderEffect.createChainEffect(RenderEffect.createRuntimeShaderEffect(shader, "content"), frost).asComposeRenderEffect()
}

/** Liquid glass matching iOS. The tint keeps text on top readable whatever scrolls underneath. */
internal fun Modifier.glass(shape: Shape, corner: androidx.compose.ui.unit.Dp = 200.dp, source: Backdrop? = null): Modifier = composed {
    val backdrop = source ?: LocalBackdrop.current
    val colors = MaterialTheme.colorScheme
    val dark = colors.background.luminance() < .5f
    val edge = if (dark) colors.onSurface.copy(.14f) else colors.surface.copy(.9f)
    if (backdrop == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.S)
        return@composed clip(shape).background(if (dark) colors.surfaceContainerHigh else colors.surface).border(.8.dp, edge, shape)
    val pane = rememberGraphicsLayer()
    var origin by remember { mutableStateOf(Offset.Zero) }
    var shaped by remember { mutableStateOf(IntSize.Zero) }
    onGloballyPositioned { origin = it.positionOnScreen() }.clip(shape).drawWithContent {
        val area = IntSize(size.width.toInt(), size.height.toInt())
        if (area != shaped && area.width > 0 && area.height > 0) {
            pane.renderEffect = glassEffect(area, corner.toPx(), 18.dp.toPx(), 12.dp.toPx())
            shaped = area
        }
        val shift = backdrop.origin - origin
        pane.record { translate(shift.x, shift.y) { drawLayer(backdrop.layer) } }
        drawLayer(pane)
        drawRect(colors.surface.copy(if (dark) .74f else .80f))
        drawContent()
    }.border(.8.dp, edge, shape)
}
