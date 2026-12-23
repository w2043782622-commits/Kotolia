@file:OptIn(ExperimentalMaterial3Api::class)

package com.siulyn.kotolia.shared

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.spring
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import androidx.core.view.WindowCompat

/** A question that springs in at the centre, with its answers as capsules along the foot. */
@Composable
internal fun SoftAlert(
    onDismissRequest: () -> Unit, confirmButton: @Composable () -> Unit, modifier: Modifier = Modifier,
    dismissButton: (@Composable () -> Unit)? = null, title: (@Composable () -> Unit)? = null, text: (@Composable () -> Unit)? = null,
    properties: DialogProperties = DialogProperties(),
    alternativeButton: (@Composable () -> Unit)? = null,
) {
    val colors = MaterialTheme.colorScheme
    val dark = colors.background.luminance() < .5f
    Dialog(onDismissRequest, DialogProperties(properties.dismissOnBackPress, properties.dismissOnClickOutside, usePlatformDefaultWidth = false)) {
        val entry = remember { Animatable(0f) }
        LaunchedEffect(Unit) { entry.animateTo(1f, spring(dampingRatio = .72f, stiffness = 420f)) }
        CompositionLocalProvider(LocalPageBackdrop provides null, LocalContentColor provides colors.onSurface) {
            Column(modifier.padding(24.dp).widthIn(max = 380.dp).fillMaxWidth().graphicsLayer {
                val scale = .86f + .14f * entry.value
                scaleX = scale
                scaleY = scale
                alpha = (entry.value * 2.4f).coerceIn(0f, 1f)
                shadowElevation = 20.dp.toPx()
                shape = RoundedCornerShape(32.dp)
                clip = true
            }.background(if (dark) colors.surfaceContainerHigh else colors.surface).padding(20.dp)) {
                if (title != null) Box(Modifier.padding(start = 4.dp, end = 4.dp, bottom = 10.dp)) {
                    ProvideTextStyle(MaterialTheme.typography.titleLarge, title)
                }
                if (text != null) Box(Modifier.weight(1f, fill = false).padding(horizontal = 4.dp)) {
                    CompositionLocalProvider(LocalContentColor provides colors.onSurfaceVariant) {
                        ProvideTextStyle(MaterialTheme.typography.bodyLarge, text)
                    }
                }
                val accent = colors.primary.copy(if (dark) .20f else .12f)
                val quiet = colors.onSurface.copy(.07f)
                // Three answers do not fit beside each other, so they stand in one column of equal capsules.
                if (alternativeButton != null) Column(Modifier.padding(top = 20.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Answer(accent, colors.primary, Modifier.fillMaxWidth(), confirmButton)
                    Answer(accent, colors.primary, Modifier.fillMaxWidth(), alternativeButton)
                    if (dismissButton != null) Answer(quiet, colors.onSurface, Modifier.fillMaxWidth(), dismissButton)
                } else Row(Modifier.padding(top = 20.dp).height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    val half = Modifier.weight(1f).fillMaxHeight()
                    if (dismissButton != null) Answer(quiet, colors.onSurface, half, dismissButton)
                    Answer(accent, colors.primary, half, confirmButton)
                }
            }
        }
    }
}

@Composable
private fun Answer(fill: Color, ink: Color, modifier: Modifier, button: @Composable () -> Unit) {
    // Callers pass plain text buttons, which fill the capsule and take its colour.
    val scheme = MaterialTheme.colorScheme.copy(primary = ink)
    Box(modifier.heightIn(min = 48.dp).clip(CircleShape).background(fill), propagateMinConstraints = true) {
        MaterialTheme(scheme) { button() }
    }
}

/** A sheet with a slim handle and the same corners everywhere. */
@Composable
internal fun SoftSheet(
    onDismissRequest: () -> Unit, modifier: Modifier = Modifier,
    sheetState: SheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
    containerColor: Color = MaterialTheme.colorScheme.background,
    dragHandle: (@Composable () -> Unit)? = { SheetHandle(Modifier.padding(top = 8.dp, bottom = 12.dp)) },
    content: @Composable ColumnScope.() -> Unit,
) = ModalBottomSheet(onDismissRequest, modifier, sheetState = sheetState, containerColor = containerColor, dragHandle = dragHandle,
    shape = RoundedCornerShape(topStart = 34.dp, topEnd = 34.dp)) {
    CompositionLocalProvider(LocalPageBackdrop provides null) { content() }
}

@Composable
internal fun SheetHandle(modifier: Modifier = Modifier) {
    Box(modifier.size(38.dp, 5.dp).background(MaterialTheme.colorScheme.onSurface.copy(.22f), CircleShape))
}

/** A page in its own window. It sets its own status icons instead of inheriting those meant for a picture behind it. */
@Composable
internal fun FullDialog(onDismissRequest: () -> Unit, content: @Composable () -> Unit) {
    Dialog(onDismissRequest, DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        val view = LocalView.current
        val light = MaterialTheme.colorScheme.background.luminance() > .5f
        SideEffect {
            val window = (view.parent as? DialogWindowProvider)?.window ?: return@SideEffect
            WindowCompat.getInsetsController(window, view).isAppearanceLightStatusBars = light
        }
        CompositionLocalProvider(LocalPageBackdrop provides null, content = content)
    }
}
