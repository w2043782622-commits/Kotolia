package com.siulyn.kotolia.playback

import android.content.res.Configuration
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.MutableTransitionState
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.shared.Group
import com.siulyn.kotolia.shared.SpeedDialog
import com.siulyn.kotolia.shared.speedLabel
import com.siulyn.kotolia.subtitles.subtitleDisplayOptions
import kotlin.math.roundToInt
import com.siulyn.kotolia.shared.PopMenu
import com.siulyn.kotolia.shared.PopMenuItem
import com.siulyn.kotolia.shared.SoftSheet
import com.siulyn.kotolia.shared.SoftSlider

@Composable
internal fun PlayerDrawer(
    options: PlayerOptions, modifier: Modifier, actions: @Composable () -> Unit, cover: (() -> Unit)?,
    hasSubtitles: Boolean, episodes: @Composable () -> Unit,
) {
    if (!options.drawer) return
    val close = { options.drawer = false }
    PlaybackPanel(modifier, close, actions = { if (options.fullscreen) actions() }) {
        if (options.fullscreen) episodes()
        PlaybackPreferences(options.speed, options.holdSpeed, options.fit.ordinal, (options.zoom * 100).roundToInt(),
            maxZoom = 300) { key, value ->
            when (key) {
                "speed" -> options.speed = value.toFloat()
                "hold" -> options.chooseHoldSpeed(value.toFloat())
                "fit" -> options.fit = VideoFit.entries[value.toInt()]
                "zoom" -> options.adjustZoom(value.toFloat() / 100)
            }
        }
        Group {
            if (options.fullscreen && !hasSubtitles) {
                SettingLine(Icons.Rounded.Subtitles, stringResource(R.string.subtitle_actions)) {
                    close()
                    options.exitFullscreen()
                }
            }
            val modes = subtitleDisplayOptions()
            SettingMenu(Icons.Rounded.ClosedCaption, stringResource(R.string.subtitle_display), modes.values.toList(),
                modes.keys.indexOf(options.mode)) { options.display(modes.keys.elementAt(it)) }
            val sizes = listOf(16, 20, 24)
            SettingMenu(Icons.Rounded.FormatSize, stringResource(R.string.subtitle_size),
                listOf(stringResource(R.string.standard), stringResource(R.string.large), stringResource(R.string.extra_large)),
                sizes.indexOf(options.font)) { options.chooseFont(sizes[it]) }
            SettingLine(Icons.Rounded.OpenWith, stringResource(R.string.adjust_subtitle_box),
                modifier = Modifier.testTag("player.adjust")) { options.adjustBox() }
            if (cover != null) SettingLine(Icons.Rounded.Photo, stringResource(R.string.frame_cover)) { close(); cover() }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun PlaybackPanel(
    modifier: Modifier = Modifier.fillMaxSize(), close: () -> Unit, actions: @Composable () -> Unit = {},
    content: @Composable ColumnScope.() -> Unit,
) {
    val title = stringResource(R.string.player_options)
    val scroll = rememberScrollState()
    val body: @Composable (() -> Unit) -> Unit = { dismiss ->
        Column(Modifier.fillMaxWidth().semantics { paneTitle = title }.testTag("player.drawer")) {
            Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(title, Modifier.weight(1f), style = MaterialTheme.typography.titleLarge)
                actions()
                IconButton(dismiss) { Icon(Icons.Rounded.Close, stringResource(R.string.close)) }
            }
            Column(Modifier.fillMaxWidth().weight(1f, fill = false).verticalScroll(scroll)
                .padding(horizontal = 14.dp, vertical = 10.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp), content = content)
        }
    }
    if (LocalConfiguration.current.orientation == Configuration.ORIENTATION_LANDSCAPE) {
        val visible = remember { MutableTransitionState(false).apply { targetState = true } }
        val dismiss = { visible.targetState = false }
        BackHandler(onBack = dismiss)
        LaunchedEffect(visible.isIdle, visible.targetState) {
            if (visible.isIdle && !visible.targetState) close()
        }
        BoxWithConstraints(modifier) {
            val width = minOf(360.dp, maxWidth * .88f)
            Box(Modifier.matchParentSize().background(Color.Black.copy(.32f))
                .clickable(onClickLabel = stringResource(R.string.close), onClick = dismiss))
            AnimatedVisibility(visibleState = visible, modifier = Modifier.align(Alignment.CenterEnd),
                enter = slideInHorizontally { it }, exit = slideOutHorizontally { it }) {
                Surface(Modifier.width(width).fillMaxHeight(),
                    shape = RoundedCornerShape(topStart = 28.dp, bottomStart = 28.dp),
                    color = MaterialTheme.colorScheme.background, shadowElevation = 5.dp) {
                    Box(Modifier.safeDrawingPadding().padding(top = 8.dp)) { body(dismiss) }
                }
            }
        }
    } else {
        SoftSheet(onDismissRequest = close, containerColor = MaterialTheme.colorScheme.background,
            sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)) {
            body(close)
        }
    }
}

@Composable
internal fun PlaybackPreferences(
    speed: Float, hold: Float, fit: Int, zoom: Int, maxZoom: Int, change: (String, Number) -> Unit,
) {
    var editingHold by remember { mutableStateOf<Boolean?>(null) }
    val colors = MaterialTheme.colorScheme
    Group {
        SettingLine(Icons.Rounded.Speed, stringResource(R.string.playback_speed), speedLabel(speed),
            modifier = Modifier.testTag("player.speed")) { editingHold = false }
        HorizontalDivider(Modifier.padding(start = 56.dp, end = 16.dp), thickness = .5.dp, color = colors.outlineVariant.copy(.55f))
        SettingLine(Icons.Rounded.TouchApp, stringResource(R.string.long_press_speed), speedLabel(hold),
            modifier = Modifier.testTag("player.holdSpeed")) { editingHold = true }
    }
    Group {
        SettingMenu(Icons.Rounded.AspectRatio, stringResource(R.string.aspect_ratio),
            listOf(stringResource(R.string.fit), stringResource(R.string.fill), stringResource(R.string.stretch), "16:9", "4:3"),
            fit) { change("fit", it) }
        val label = stringResource(R.string.web_zoom)
        Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Rounded.ZoomIn, null, tint = colors.onSurfaceVariant)
            Text(label, Modifier.weight(1f).padding(horizontal = 16.dp), style = MaterialTheme.typography.titleMedium)
            Text("$zoom%", color = colors.primary, style = MaterialTheme.typography.labelLarge)
            IconButton({ change("zoom", 100) }, enabled = zoom != 100) {
                Icon(Icons.Rounded.RestartAlt, stringResource(R.string.reset))
            }
        }
        SoftSlider(zoom.toFloat(), { change("zoom", it.roundToInt()) },
            Modifier.padding(start = 16.dp, end = 16.dp, bottom = 6.dp).testTag("player.zoom").semantics { contentDescription = label },
            valueRange = 50f..maxZoom.toFloat())
    }
    editingHold?.let { longPress ->
        SpeedDialog(if (longPress) hold else speed, longPress, { editingHold = null }) {
            change(if (longPress) "hold" else "speed", it)
        }
    }
}

@Composable
internal fun SettingLine(icon: ImageVector, label: String, value: String? = null, hint: String? = null,
                         modifier: Modifier = Modifier, onClick: () -> Unit) {
    Row(modifier.fillMaxWidth().clickable(onClick = onClick).heightIn(min = 56.dp)
        .padding(horizontal = 16.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, null, tint = MaterialTheme.colorScheme.onSurface)
        Column(Modifier.weight(1f).padding(horizontal = 16.dp)) {
            Text(label, style = MaterialTheme.typography.titleMedium)
            if (hint != null) Text(hint, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        if (value != null) {
            Text(value, Modifier.widthIn(max = 132.dp), maxLines = 1, overflow = TextOverflow.Ellipsis,
                style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.primary)
            Icon(Icons.Rounded.ArrowDropDown, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@Composable
internal fun SettingMenu(icon: ImageVector, label: String, items: List<String>, selected: Int, choose: (Int) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box(contentAlignment = Alignment.CenterEnd) {
        SettingLine(icon, label, items.getOrElse(selected) { items.first() }) { open = true }
        Box(Modifier.padding(end = 24.dp)) {
            PopMenu(open, { open = false }) {
                items.forEachIndexed { index, name ->
                    PopMenuItem(text = { Text(name, maxLines = 2, overflow = TextOverflow.Ellipsis) },
                        trailingIcon = { if (index == selected) Icon(Icons.Rounded.Check, null) },
                        onClick = { open = false; choose(index) })
                }
            }
        }
    }
}
