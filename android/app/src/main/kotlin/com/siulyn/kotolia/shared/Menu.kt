package com.siulyn.kotolia.shared

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutLinearInEasing
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.*
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.*
import androidx.compose.ui.util.lerp
import androidx.compose.ui.window.Popup
import androidx.compose.ui.window.PopupPositionProvider
import androidx.compose.ui.window.PopupProperties

// Leaves room for the shadow and for the overshoot of the opening spring.
private val halo = 28.dp
private val corner = 26.dp

/** The drop of glass between its button and the finished menu. Values above one overshoot. */
private class Droplet(private val at: () -> Float, private val from: () -> Rect, private val inset: Float, private val radius: Float) : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline {
        val t = at()
        val start = from()
        val end = Rect(inset, inset, size.width - inset, size.height - inset)
        val rect = Rect(lerp(start.left, end.left, t), lerp(start.top, end.top, t), lerp(start.right, end.right, t), lerp(start.bottom, end.bottom, t))
        // It leaves the button as a capsule and squares off as it settles.
        val round = lerp(start.minDimension / 2, radius, t.coerceIn(0f, 1f)).coerceAtMost(rect.minDimension / 2).coerceAtLeast(0f)
        return Outline.Rounded(RoundRect(rect, CornerRadius(round)))
    }
}

/** A menu that pours out of the control that opened it, and returns there. */
@Composable
internal fun PopMenu(expanded: Boolean, onDismissRequest: () -> Unit, modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) {
    var shown by remember { mutableStateOf(false) }
    val growth = remember { Animatable(0f) }
    LaunchedEffect(expanded) {
        if (expanded) shown = true
        else if (shown) {
            growth.animateTo(0f, tween(190, easing = FastOutLinearInEasing))
            shown = false
        }
    }
    if (!shown) return
    val density = LocalDensity.current
    val pad = with(density) { halo.roundToPx() }
    val margin = with(density) { 10.dp.roundToPx() }
    val status = WindowInsets.systemBars.getTop(density)
    val foot = WindowInsets.systemBars.getBottom(density)
    var start by remember { mutableStateOf(Rect.Zero) }
    val place = remember(pad, margin, status, foot) {
        object : PopupPositionProvider {
            override fun calculatePosition(anchorBounds: IntRect, windowSize: IntSize, layoutDirection: LayoutDirection, popupContentSize: IntSize): IntOffset {
                val width = popupContentSize.width - pad * 2
                val height = popupContentSize.height - pad * 2
                // The menu covers its button, sharing the corner nearest the screen edge.
                val left = if (anchorBounds.center.x > windowSize.width / 2) anchorBounds.right - width else anchorBounds.left
                val room = windowSize.height - foot - margin
                // A cover stays in sight, with its menu above or below it.
                val cover = anchorBounds.height > with(density) { 80.dp.toPx() }
                val top = when {
                    cover && anchorBounds.bottom + margin + height <= room -> anchorBounds.bottom + margin
                    cover -> anchorBounds.top - margin - height
                    anchorBounds.top + height <= room -> anchorBounds.top
                    else -> anchorBounds.bottom - height
                }
                val x = left.coerceIn(margin, maxOf(margin, windowSize.width - width - margin))
                val y = top.coerceIn(status + margin, maxOf(status + margin, windowSize.height - foot - height - margin))
                val drop = with(density) { 22.dp.toPx() }
                val half = Offset(minOf(anchorBounds.width / 2f, drop).coerceAtLeast(drop / 2), minOf(anchorBounds.height / 2f, drop).coerceAtLeast(drop / 2))
                val centre = Offset(anchorBounds.center.x - x + pad.toFloat(), anchorBounds.center.y - y + pad.toFloat())
                start = Rect(centre.x - half.x, centre.y - half.y, centre.x + half.x, centre.y + half.y)
                return IntOffset(x - pad, y - pad)
            }
        }
    }
    val backdrop = LocalPageBackdrop.current
    Popup(place, onDismissRequest, PopupProperties(focusable = true, clippingEnabled = false)) {
        LaunchedEffect(Unit) { if (expanded) growth.animateTo(1f, spring(dampingRatio = .75f, stiffness = 400f)) }
        val shape = remember { Droplet({ growth.value }, { start }, with(density) { halo.toPx() }, with(density) { corner.toPx() }) }
        val colors = MaterialTheme.colorScheme
        val dark = colors.background.luminance() < .5f
        Box(Modifier.graphicsLayer {
            this.shape = shape
            clip = true
            alpha = (growth.value * 6f).coerceIn(0f, 1f)
            shadowElevation = 16.dp.toPx() * growth.value.coerceIn(0f, 1f)
            ambientShadowColor = Color.Black.copy(.5f)
            spotShadowColor = Color.Black.copy(.5f)
        }) {
            Box(Modifier.matchParentSize().then(
                if (backdrop != null) Modifier.glass(RectangleShape, corner, backdrop)
                else Modifier.background(if (dark) colors.surfaceContainerHigh else colors.surface)))
            Column(modifier.padding(halo).graphicsLayer {
                val t = growth.value
                alpha = ((t - .3f) / .5f).coerceIn(0f, 1f)
                val scale = lerp(.72f, 1f, t)
                scaleX = scale
                scaleY = scale
                transformOrigin = TransformOrigin(
                    ((start.center.x - halo.toPx()) / size.width).coerceIn(0f, 1f), ((start.center.y - halo.toPx()) / size.height).coerceIn(0f, 1f))
                val haze = (1f - t).coerceIn(0f, 1f) * 14.dp.toPx()
                renderEffect = if (haze > .5f && android.os.Build.VERSION.SDK_INT >= 31) BlurEffect(haze, haze, TileMode.Decal) else null
            }.widthIn(min = 196.dp, max = 304.dp).width(IntrinsicSize.Max).heightIn(max = 560.dp).verticalScroll(rememberScrollState()).padding(8.dp)) {
                CompositionLocalProvider(LocalContentColor provides colors.onSurface) { content() }
            }
        }
    }
}

@Composable
internal fun PopMenuItem(
    text: @Composable () -> Unit, onClick: () -> Unit, modifier: Modifier = Modifier,
    leadingIcon: (@Composable () -> Unit)? = null, trailingIcon: (@Composable () -> Unit)? = null, enabled: Boolean = true,
) {
    val source = remember { MutableInteractionSource() }
    val pressed by source.collectIsPressedAsState()
    val ink = LocalContentColor.current
    Row(modifier.fillMaxWidth().pressScale(source, .97f)
        .background(ink.copy(if (pressed) .10f else 0f), RoundedCornerShape(18.dp))
        .clickable(source, null, enabled, role = Role.Button, onClick = onClick)
        .graphicsLayer { alpha = if (enabled) 1f else .38f }
        .heightIn(min = 48.dp).padding(horizontal = 12.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        if (leadingIcon != null) Box(Modifier.size(22.dp), contentAlignment = Alignment.Center) { leadingIcon() }
        Box(Modifier.weight(1f)) { ProvideTextStyle(MaterialTheme.typography.bodyLarge, text) }
        trailingIcon?.invoke()
    }
}

/** Frequent actions stand side by side, so a long menu stays short. */
@Composable
internal fun PopMenuGroup(content: @Composable RowScope.() -> Unit) {
    Row(Modifier.fillMaxWidth(), content = content)
}

@Composable
internal fun RowScope.PopMenuAction(icon: ImageVector, label: Int, onClick: () -> Unit) {
    val source = remember { MutableInteractionSource() }
    val pressed by source.collectIsPressedAsState()
    val ink = LocalContentColor.current
    Column(Modifier.weight(1f).pressScale(source, .93f).background(ink.copy(if (pressed) .10f else 0f), RoundedCornerShape(18.dp))
        .clickable(source, null, role = Role.Button, onClick = onClick).padding(horizontal = 2.dp, vertical = 10.dp),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(5.dp)) {
        Icon(icon, null, Modifier.size(23.dp))
        Text(stringResource(label), style = MaterialTheme.typography.labelSmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
internal fun PopMenuDivider() =
    HorizontalDivider(Modifier.padding(horizontal = 12.dp, vertical = 5.dp), .8.dp, LocalContentColor.current.copy(.10f))
