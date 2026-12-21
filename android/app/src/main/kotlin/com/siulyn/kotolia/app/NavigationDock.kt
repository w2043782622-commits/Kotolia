package com.siulyn.kotolia.app

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.*
import com.siulyn.kotolia.R
import com.siulyn.kotolia.shared.Motion
import kotlin.math.roundToInt

private val destinations = listOf(
    R.string.explore to Icons.Rounded.Public,
    R.string.library to Icons.Rounded.VideoLibrary,
    R.string.settings to Icons.Rounded.Settings,
)

@Composable
internal fun NavigationDock(tab: Int, select: (Int) -> Unit, onHeight: (Dp) -> Unit, modifier: Modifier = Modifier) {
    val colors = MaterialTheme.colorScheme
    val density = LocalDensity.current
    val position by animateFloatAsState(tab.toFloat(),
        spring(dampingRatio = .86f, stiffness = 470f), label = "Tab position")
    Box(modifier.fillMaxWidth().background(Brush.verticalGradient(
        listOf(colors.background.copy(alpha = 0f), colors.background.copy(alpha = .86f)),
    )).onSizeChanged { onHeight(with(density) { it.height.toDp() }) }
        .padding(horizontal = 20.dp, vertical = 10.dp), contentAlignment = Alignment.Center) {
        BoxWithConstraints(Modifier.widthIn(max = 440.dp).fillMaxWidth()
            .shadow(9.dp, CircleShape, ambientColor = colors.onSurface.copy(.16f),
                spotColor = colors.onSurface.copy(.22f))
            .background(colors.surface.copy(alpha = .97f), CircleShape)
            .border(1.dp, colors.outlineVariant.copy(.32f), CircleShape)
            .padding(5.dp)) {
            val cell = maxWidth / destinations.size
            Box(Modifier.matchParentSize()) {
                Box(Modifier.width(cell).fillMaxHeight()
                    .offset { IntOffset((cell.toPx() * position.coerceIn(0f, destinations.lastIndex.toFloat())).roundToInt(), 0) }
                    .background(colors.secondaryContainer, CircleShape))
            }
            Row(Modifier.fillMaxWidth().selectableGroup()) {
                destinations.forEachIndexed { index, (label, icon) ->
                    DockTab(stringResource(label), icon, index == tab) { if (index != tab) select(index) }
                }
            }
        }
    }
}

@Composable
private fun RowScope.DockTab(label: String, icon: ImageVector, selected: Boolean, click: () -> Unit) {
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) .9f else if (selected) 1.07f else 1f,
        spring(dampingRatio = .72f, stiffness = 650f), label = "Tab press")
    val colors = MaterialTheme.colorScheme
    val ink by animateColorAsState(if (selected) colors.primary else colors.onSurfaceVariant,
        tween(Motion.Emphasis), label = "Tab tint")
    Column(Modifier.weight(1f).heightIn(min = 54.dp)
        .selectable(selected, interactionSource = interaction, indication = null, role = Role.Tab, onClick = click)
        .padding(horizontal = 4.dp, vertical = 5.dp),
        verticalArrangement = Arrangement.spacedBy(2.dp, Alignment.CenterVertically),
        horizontalAlignment = Alignment.CenterHorizontally) {
        Icon(icon, null, Modifier.size(23.dp).graphicsLayer { scaleX = scale; scaleY = scale }, tint = ink)
        Text(label, color = ink, style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold,
            maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}
