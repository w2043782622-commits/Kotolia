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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.*
import com.siulyn.kotolia.R
import com.siulyn.kotolia.shared.Motion
import com.siulyn.kotolia.shared.glass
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
    // On its side a phone has little height to give away, so the names move next to their icons.
    val short = LocalConfiguration.current.screenHeightDp < 480
    val position by animateFloatAsState(tab.toFloat(),
        spring(dampingRatio = .74f, stiffness = 380f), label = "Tab position")
    Box(modifier.fillMaxWidth().onSizeChanged { onHeight(with(density) { it.height.toDp() }) }
        .navigationBarsPadding().padding(horizontal = 24.dp).padding(top = 10.dp, bottom = if (short) 2.dp else 6.dp), contentAlignment = Alignment.Center) {
        BoxWithConstraints(Modifier.widthIn(max = if (short) 380.dp else 440.dp).fillMaxWidth()
            .shadow(14.dp, CircleShape, ambientColor = Color.Black.copy(.18f), spotColor = Color.Black.copy(.26f))
            .glass(CircleShape).padding(if (short) 3.dp else 4.dp)) {
            val cell = maxWidth / destinations.size
            Box(Modifier.matchParentSize()) {
                Box(Modifier.width(cell).fillMaxHeight()
                    .offset { IntOffset((cell.toPx() * position.coerceIn(0f, destinations.lastIndex.toFloat())).roundToInt(), 0) }
                    .background(colors.onSurface.copy(.09f), CircleShape))
            }
            Row(Modifier.fillMaxWidth().selectableGroup()) {
                destinations.forEachIndexed { index, (label, icon) ->
                    DockTab(stringResource(label), icon, index == tab, short) { if (index != tab) select(index) }
                }
            }
        }
    }
}

@Composable
private fun RowScope.DockTab(label: String, icon: ImageVector, selected: Boolean, short: Boolean, click: () -> Unit) {
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) .9f else if (selected) 1.07f else 1f,
        spring(dampingRatio = .72f, stiffness = 650f), label = "Tab press")
    val colors = MaterialTheme.colorScheme
    val ink by animateColorAsState(if (selected) colors.primary else colors.onSurface.copy(.74f),
        tween(Motion.Emphasis), label = "Tab tint")
    val place = Modifier.weight(1f).heightIn(min = if (short) 42.dp else 54.dp)
        .selectable(selected, interactionSource = interaction, indication = null, role = Role.Tab, onClick = click)
        .padding(horizontal = 4.dp, vertical = 5.dp)
    val content: @Composable () -> Unit = {
        Icon(icon, null, Modifier.size(if (short) 20.dp else 23.dp).graphicsLayer { scaleX = scale; scaleY = scale }, tint = ink)
        Text(label, color = ink, style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold,
            maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
    if (short) Row(place, Arrangement.spacedBy(7.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) { content() }
    else Column(place, Arrangement.spacedBy(2.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) { content() }
}
