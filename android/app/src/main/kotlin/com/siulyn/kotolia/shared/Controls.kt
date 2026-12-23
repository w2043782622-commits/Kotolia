@file:OptIn(ExperimentalMaterial3Api::class)

package com.siulyn.kotolia.shared

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.interaction.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.ContentDrawScope
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.node.DelegatableNode
import androidx.compose.ui.node.DrawModifierNode
import androidx.compose.ui.node.invalidateDraw
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.util.lerp
import kotlin.math.abs
import kotlinx.coroutines.launch

/** Rows dim and give slightly under the finger instead of showing a ripple. */
internal object PressDim : IndicationNodeFactory {
    override fun create(interactionSource: InteractionSource): DelegatableNode = PressDimNode(interactionSource)
    override fun equals(other: Any?) = other === this
    override fun hashCode() = 1
}

private class PressDimNode(private val source: InteractionSource) : Modifier.Node(), DrawModifierNode {
    private val depth = Animatable(0f)
    override fun onAttach() {
        coroutineScope.launch {
            source.interactions.collect {
                val target = if (it is PressInteraction.Press) 1f else if (it is PressInteraction.Release || it is PressInteraction.Cancel) 0f else return@collect
                launch { depth.animateTo(target, if (target > 0) tween(90) else spring(.8f, 380f)) { invalidateDraw() } }
            }
        }
    }
    override fun ContentDrawScope.draw() {
        scale(1f - .018f * depth.value) { this@draw.drawContent() }
        if (depth.value > 0f) drawRect(Color(0xFF7088A8).copy(alpha = .13f * depth.value.coerceIn(0f, 1f)))
    }
}

/** The thumb stretches while it crosses, like a drop pulled from one side to the other. */
@Composable
internal fun SoftSwitch(checked: Boolean, onCheckedChange: ((Boolean) -> Unit)?, modifier: Modifier = Modifier, enabled: Boolean = true) {
    val colors = MaterialTheme.colorScheme
    val source = remember { MutableInteractionSource() }
    val pressed by source.collectIsPressedAsState()
    val at by animateFloatAsState(if (checked) 1f else 0f, spring(dampingRatio = .72f, stiffness = 420f), label = "Switch")
    val hold by animateFloatAsState(if (pressed) 1f else 0f, spring(.7f, 600f), label = "Switch hold")
    val track by animateColorAsState(if (checked) colors.primary else colors.onSurface.copy(.17f), tween(200), label = "Switch track")
    val thumb = if (checked) colors.onPrimary else Color.White
    val toggle = if (onCheckedChange == null) Modifier else Modifier.minimumInteractiveComponentSize()
        .toggleable(checked, source, null, enabled, Role.Switch, onCheckedChange)
    Box(modifier.then(toggle).graphicsLayer { alpha = if (enabled) 1f else .4f }.size(58.dp, 30.dp).drawBehind {
        drawRoundRect(track, cornerRadius = CornerRadius(size.height / 2))
        val gap = 3.dp.toPx()
        val tall = size.height - gap * 2
        val stretch = (1f - abs(at.coerceIn(0f, 1f) * 2 - 1f)) * 9.dp.toPx() + hold * 5.dp.toPx()
        val wide = 33.dp.toPx() + stretch
        val x = lerp(gap, size.width - gap - wide, at).coerceIn(gap - 2.dp.toPx(), size.width - gap - wide + 2.dp.toPx())
        drawRoundRect(Color.Black.copy(.10f), Offset(x, gap + 1.dp.toPx()), Size(wide, tall), CornerRadius(tall / 2))
        drawRoundRect(thumb, Offset(x, gap), Size(wide, tall), CornerRadius(tall / 2))
    })
}

/** A slim track with a thumb that swells while it is held. */
@Composable
internal fun SoftSlider(
    value: Float, onValueChange: (Float) -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true,
    valueRange: ClosedFloatingPointRange<Float> = 0f..1f, onValueChangeFinished: (() -> Unit)? = null,
) {
    val source = remember { MutableInteractionSource() }
    val dragged by source.collectIsDraggedAsState()
    val pressed by source.collectIsPressedAsState()
    val swell by animateFloatAsState(if (dragged || pressed) 1f else 0f, spring(.62f, 460f), label = "Slider")
    val colors = MaterialTheme.colorScheme
    Slider(value, onValueChange, modifier, enabled, valueRange = valueRange, onValueChangeFinished = onValueChangeFinished, interactionSource = source,
        thumb = {
            Box(Modifier.size(36.dp, 24.dp).graphicsLayer { scaleX = 1f + swell * .2f; scaleY = 1f + swell * .25f }
                .shadow(5.dp, CircleShape).background(Color.White, CircleShape))
        },
        track = { state ->
            val part = (state.value - valueRange.start) / (valueRange.endInclusive - valueRange.start)
            Box(Modifier.fillMaxWidth().height(6.dp).background(colors.onSurface.copy(.13f), CircleShape)) {
                Box(Modifier.fillMaxWidth(part.coerceIn(0f, 1f)).fillMaxHeight().background(colors.primary, CircleShape))
            }
        })
}

@Composable
internal fun SoftCheck(checked: Boolean, onCheckedChange: ((Boolean) -> Unit)?, modifier: Modifier = Modifier) {
    val colors = MaterialTheme.colorScheme
    val source = remember { MutableInteractionSource() }
    val mark by animateFloatAsState(if (checked) 1f else 0f, spring(.55f, 520f), label = "Check")
    val toggle = if (onCheckedChange == null) Modifier else Modifier.minimumInteractiveComponentSize()
        .toggleable(checked, source, null, role = Role.Checkbox, onValueChange = onCheckedChange)
    Box(modifier.then(toggle).size(25.dp).border(1.8.dp, colors.onSurface.copy(.28f), CircleShape), androidx.compose.ui.Alignment.Center) {
        Box(Modifier.matchParentSize().graphicsLayer { scaleX = mark; scaleY = mark; alpha = mark.coerceIn(0f, 1f) }
            .background(colors.primary, CircleShape), androidx.compose.ui.Alignment.Center) {
            Icon(Icons.Rounded.Check, null, Modifier.size(17.dp), tint = colors.onPrimary)
        }
    }
}

@Composable
internal fun SoftProgress(progress: () -> Float, modifier: Modifier = Modifier, color: Color = MaterialTheme.colorScheme.primary) =
    LinearProgressIndicator(progress, modifier, color, MaterialTheme.colorScheme.onSurface.copy(.12f), gapSize = 0.dp, drawStopIndicator = {})

@Composable
internal fun SoftProgress(modifier: Modifier = Modifier) =
    LinearProgressIndicator(modifier, trackColor = MaterialTheme.colorScheme.onSurface.copy(.12f), gapSize = 0.dp)

/** A filled field without an outline. The fill deepens on focus, and errors tint it. */
@Composable
internal fun SoftField(
    value: String, onValueChange: (String) -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true,
    textStyle: TextStyle = LocalTextStyle.current.copy(color = MaterialTheme.colorScheme.onSurface),
    label: (@Composable () -> Unit)? = null, placeholder: (@Composable () -> Unit)? = null,
    leadingIcon: (@Composable () -> Unit)? = null, trailingIcon: (@Composable () -> Unit)? = null,
    suffix: (@Composable () -> Unit)? = null, supportingText: (@Composable () -> Unit)? = null, isError: Boolean = false,
    visualTransformation: VisualTransformation = VisualTransformation.None, keyboardOptions: KeyboardOptions = KeyboardOptions.Default,
    keyboardActions: KeyboardActions = KeyboardActions.Default, singleLine: Boolean = false,
    minLines: Int = 1, maxLines: Int = if (singleLine) 1 else Int.MAX_VALUE, shape: Shape = MaterialTheme.shapes.medium,
) {
    val source = remember { MutableInteractionSource() }
    TextField(value, onValueChange, modifier, enabled, textStyle = textStyle, label = label, placeholder = placeholder,
        leadingIcon = leadingIcon, trailingIcon = trailingIcon, suffix = suffix, supportingText = supportingText, isError = isError,
        visualTransformation = visualTransformation, keyboardOptions = keyboardOptions, keyboardActions = keyboardActions,
        singleLine = singleLine, maxLines = maxLines, minLines = minLines, interactionSource = source, shape = shape,
        colors = fieldColors(source, isError))
}

@Composable
internal fun keyboardOpen(): Boolean {
    val keyboard = WindowInsets.ime
    val density = LocalDensity.current
    val open by remember(keyboard, density) { derivedStateOf { keyboard.getBottom(density) > 0 } }
    return open
}

/** The keyboard of a phone held sideways leaves room for little more than the field being typed in. */
@Composable
internal fun keyboardCrowds() = keyboardOpen() && LocalConfiguration.current.screenHeightDp < 480

/** The same field for callers that also control the selection. */
@Composable
internal fun SoftField(
    value: TextFieldValue, onValueChange: (TextFieldValue) -> Unit, modifier: Modifier = Modifier,
    label: (@Composable () -> Unit)? = null, placeholder: (@Composable () -> Unit)? = null,
    leadingIcon: (@Composable () -> Unit)? = null, trailingIcon: (@Composable () -> Unit)? = null,
    textStyle: TextStyle = LocalTextStyle.current.copy(color = MaterialTheme.colorScheme.onSurface),
    supportingText: (@Composable () -> Unit)? = null, isError: Boolean = false,
    keyboardOptions: KeyboardOptions = KeyboardOptions.Default, keyboardActions: KeyboardActions = KeyboardActions.Default,
    singleLine: Boolean = false, minLines: Int = 1, maxLines: Int = if (singleLine) 1 else Int.MAX_VALUE,
    shape: Shape = MaterialTheme.shapes.medium,
) {
    val source = remember { MutableInteractionSource() }
    TextField(value, onValueChange, modifier, textStyle = textStyle, label = label, placeholder = placeholder,
        leadingIcon = leadingIcon, trailingIcon = trailingIcon,
        supportingText = supportingText, isError = isError, keyboardOptions = keyboardOptions, keyboardActions = keyboardActions,
        singleLine = singleLine, minLines = minLines, maxLines = maxLines, interactionSource = source, shape = shape,
        colors = fieldColors(source, isError))
}

@Composable
private fun fieldColors(source: InteractionSource, isError: Boolean): TextFieldColors {
    val colors = MaterialTheme.colorScheme
    val focused by source.collectIsFocusedAsState()
    val fill by animateColorAsState(when {
        isError -> colors.error.copy(.12f)
        focused -> colors.primary.copy(.10f)
        else -> colors.onSurface.copy(.055f)
    }, label = "Field")
    return TextFieldDefaults.colors(
        focusedContainerColor = fill, unfocusedContainerColor = fill, disabledContainerColor = fill, errorContainerColor = fill,
        focusedIndicatorColor = Color.Transparent, unfocusedIndicatorColor = Color.Transparent,
        disabledIndicatorColor = Color.Transparent, errorIndicatorColor = Color.Transparent)
}
