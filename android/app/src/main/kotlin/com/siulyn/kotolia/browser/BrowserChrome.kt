package com.siulyn.kotolia.browser

import android.net.Uri
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.ArrowForward
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.testTagsAsResourceId
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.lerp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.shared.PopMenu
import com.siulyn.kotolia.shared.PopMenuAction
import com.siulyn.kotolia.shared.PopMenuDivider
import com.siulyn.kotolia.shared.PopMenuGroup
import com.siulyn.kotolia.shared.PopMenuItem
import com.siulyn.kotolia.shared.SoftProgress
import com.siulyn.kotolia.shared.SoftSwitch

internal data class BrowserBarLayout(
    val width: Dp, val height: Dp, val compact: Boolean, val videoButton: Boolean, val tabsButton: Boolean,
)

/** Switch to the host before shrinking. Restore all buttons only once their full width is available. */
internal fun browserBarLayout(
    available: Dp, hostWidth: Dp, videoFound: Boolean, collapsed: Boolean, progress: Float,
): BrowserBarLayout {
    val full = minOf(available, 580.dp)
    val decoration = if (videoFound) 84.dp else 60.dp
    val small = minOf(full, (hostWidth + decoration).coerceIn(144.dp, 280.dp))
    val amount = progress.coerceIn(0f, 1f)
    val compact = collapsed || amount > 0f
    return BrowserBarLayout(
        lerp(full, small, amount).coerceIn(small, full), lerp(58.dp, 48.dp, amount), compact,
        !compact && videoFound && full >= 276.dp, !compact && full >= 228.dp,
    )
}

@Composable
private fun BrowserBar(
    modifier: Modifier, host: String, videoFound: Boolean, collapsed: Boolean,
    content: @Composable (BrowserBarLayout) -> Unit,
) {
    val colors = MaterialTheme.colorScheme
    val amount by animateFloatAsState(if (collapsed) 1f else 0f, spring(.86f, 520f, .002f), label = "Browser controls")
    val measure = rememberTextMeasurer()
    val style = MaterialTheme.typography.labelLarge
    val density = LocalDensity.current
    val hostWidth = remember(host, measure, style, density) {
        with(density) { measure.measure(host, style, maxLines = 1).size.width.toDp() }
    }
    BoxWithConstraints(
        modifier.windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Horizontal + WindowInsetsSides.Bottom))
            .padding(horizontal = 12.dp, vertical = 10.dp).semantics { testTagsAsResourceId = true },
        contentAlignment = Alignment.BottomCenter,
    ) {
        val layout = browserBarLayout(maxWidth, hostWidth, videoFound, collapsed, amount)
        Surface(
            Modifier.width(layout.width).testTag("browser.toolbar"),
            color = colors.surface.copy(alpha = .98f), shape = CircleShape,
            border = BorderStroke(.8.dp, colors.onSurface.copy(alpha = .06f)), shadowElevation = 12.dp,
        ) { content(layout) }
    }
}

@Composable
internal fun BrowserChrome(
    store: LibraryStore, modifier: Modifier,
    url: String,
    compact: Boolean,
    progress: Int,
    saved: Boolean,
    canGoForward: Boolean,
    videoFound: Boolean,
    tabCount: Int, overview: () -> Unit,
    downloadCount: Int, find: () -> Unit, share: () -> Unit, history: () -> Unit,
    openTab: (Int) -> Unit, downloads: () -> Unit, inlinePlayer: Boolean, togglePlayer: () -> Unit,
    blockAds: Boolean, toggleAds: () -> Unit,
    expand: () -> Unit,
    back: () -> Unit,
    forward: () -> Unit,
    bookmark: () -> Unit,
    refresh: () -> Unit,
    showVideo: () -> Unit,
    engine: SearchEngine, address: (String, SearchEngine) -> Boolean,
) {
    var more by remember { mutableStateOf(false) }
    var editing by remember { mutableStateOf(false) }
    val host = remember(url) { Uri.parse(url).host.orEmpty() }
    val colors = MaterialTheme.colorScheme
    val collapsed = compact && !more && !editing
    val loading = progress in 1..99
    BrowserBar(modifier, host, videoFound, collapsed) { layout ->
        if (layout.compact) {
            Row(
                Modifier.fillMaxWidth().testTag("browser.compact")
                    .clickable(onClickLabel = stringResource(R.string.expand_browser), onClick = expand)
                    .heightIn(min = layout.height).padding(horizontal = 18.dp),
                horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                if (videoFound) Icon(Icons.Rounded.SmartDisplay, stringResource(R.string.videos_found),
                    Modifier.size(18.dp), tint = colors.primary)
                Text(host, Modifier.weight(1f, fill = false), maxLines = 1, overflow = TextOverflow.Ellipsis,
                    style = MaterialTheme.typography.labelLarge)
                Icon(Icons.Rounded.ExpandLess, null, Modifier.size(18.dp))
            }
        } else Row(
            Modifier.fillMaxWidth().padding(horizontal = 4.dp, vertical = 5.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            // At the start of a tab's history, back returns to the browser's front page.
            IconButton(back, Modifier.testTag("browser.back")) {
                Icon(Icons.AutoMirrored.Rounded.ArrowBack, stringResource(R.string.go_back))
            }
            Surface(
                onClick = { editing = true },
                modifier = Modifier.weight(1f).testTag("browser.address"),
                color = colors.onSurface.copy(alpha = .055f), shape = CircleShape,
            ) {
                Box(Modifier.heightIn(min = 48.dp), contentAlignment = Alignment.Center) {
                    Text(host, Modifier.padding(horizontal = 12.dp), maxLines = 1,
                        overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.labelLarge)
                    if (loading) SoftProgress(
                        progress = { progress / 100f },
                        modifier = Modifier.align(Alignment.BottomCenter).fillMaxWidth().height(2.dp),
                    )
                }
            }
            if (layout.videoButton) IconButton(showVideo) {
                BadgedBox(badge = { if (videoFound) Badge(containerColor = colors.primary) }) {
                    Icon(Icons.Rounded.SmartDisplay,
                        stringResource(if (videoFound) R.string.videos_found else R.string.web_video),
                        tint = if (videoFound) colors.primary else colors.onSurfaceVariant)
                }
            }
            val tabsLabel = stringResource(R.string.browser_tabs)
            if (layout.tabsButton) IconButton(overview, Modifier.testTag("browser.tabs")) {
                Box(Modifier.size(24.dp).border(2.dp, colors.onSurfaceVariant, RoundedCornerShape(6.dp)),
                    contentAlignment = Alignment.Center) {
                    Text(if (tabCount > 99) "99+" else tabCount.toString(), style = MaterialTheme.typography.labelSmall,
                        modifier = Modifier.semantics { contentDescription = tabsLabel })
                }
            }
            Box {
                IconButton({ more = true }, Modifier.testTag("browser.more")) {
                    Icon(Icons.Rounded.MoreHoriz, stringResource(R.string.more))
                }
                PopMenu(more, { more = false }) {
                    fun pick(action: () -> Unit) = { more = false; action() }
                    PopMenuGroup {
                        if (canGoForward) PopMenuAction(Icons.AutoMirrored.Rounded.ArrowForward, R.string.go_forward, pick(forward))
                        PopMenuAction(if (loading) Icons.Rounded.Close else Icons.Rounded.Refresh,
                            if (loading) R.string.stop_loading else R.string.reload_page, pick(refresh))
                        PopMenuAction(if (saved) Icons.Rounded.Bookmark else Icons.Rounded.BookmarkBorder,
                            if (saved) R.string.remove_bookmark else R.string.bookmark_page, pick(bookmark))
                        PopMenuAction(Icons.Rounded.Share, R.string.share_page, pick(share))
                    }
                    if (!layout.tabsButton) PopMenuItem({ Text(tabsLabel) }, pick(overview), leadingIcon = { Icon(Icons.Rounded.Tab, null) })
                    if (!layout.videoButton) PopMenuItem(
                        { Text(stringResource(if (videoFound) R.string.videos_found else R.string.web_video)) }, pick(showVideo),
                        leadingIcon = { Icon(Icons.Rounded.SmartDisplay, null) })
                    PopMenuItem({ Text(stringResource(R.string.find_on_page)) }, pick(find), leadingIcon = { Icon(Icons.Rounded.Search, null) })
                    PopMenuItem({ Text(stringResource(R.string.recent_pages)) }, pick(history), leadingIcon = { Icon(Icons.Rounded.History, null) })
                    PopMenuItem({ Text(stringResource(R.string.downloads)) }, pick(downloads), leadingIcon = { Icon(Icons.Rounded.Download, null) },
                        trailingIcon = { if (downloadCount > 0) Text(downloadCount.toString(), color = colors.onSurfaceVariant) })
                    PopMenuDivider()
                    PopMenuItem({ Text(stringResource(R.string.inline_player)) }, togglePlayer,
                        leadingIcon = { Icon(Icons.Rounded.PlayCircle, null) }, trailingIcon = { SoftSwitch(inlinePlayer, null) })
                    PopMenuItem({ Text(stringResource(R.string.block_ads)) }, toggleAds,
                        leadingIcon = { Icon(Icons.Rounded.Shield, null) }, trailingIcon = { SoftSwitch(blockAds, null) })
                    PopMenuDivider()
                    PopMenuGroup {
                        PopMenuAction(Icons.Rounded.Public, R.string.explore, pick { openTab(0) })
                        PopMenuAction(Icons.Rounded.VideoLibrary, R.string.library, pick { openTab(1) })
                        PopMenuAction(Icons.Rounded.Settings, R.string.settings, pick { openTab(2) })
                    }
                }
            }
        }
    }
    if (editing) AddressEditor(store, url, engine, { editing = false }, address)
}
