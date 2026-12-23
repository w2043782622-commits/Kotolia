package com.siulyn.kotolia.browser

import com.siulyn.kotolia.core.CoreCommand
import com.siulyn.kotolia.core.Settings
import com.siulyn.kotolia.core.get
import com.siulyn.kotolia.core.set
import androidx.core.content.edit
import com.siulyn.kotolia.settings.userScriptSource
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.*
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.material3.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Cancel
import androidx.compose.material.icons.rounded.Tune
import com.siulyn.kotolia.downloads.Downloads
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.viewinterop.AndroidView
import com.siulyn.kotolia.R
import com.siulyn.kotolia.playback.fullscreenPinch
import com.siulyn.kotolia.playback.levelDrag
import com.siulyn.kotolia.playback.rememberScreenLevels
import com.siulyn.kotolia.settings.DownloadSettings
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.*
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import com.siulyn.kotolia.shared.SoftAlert
import com.siulyn.kotolia.shared.keyboardOpen

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun Browser(store: LibraryStore, tab: WebTab, openTab: (Int) -> Unit) {
    val context = LocalContext.current
    val tabs = store.tabs
    val page = remember(tab) { tab.url }
    var switcher by remember { mutableStateOf(false) }
    val media = remember(page) { WebMedia(store) }
    val density = LocalDensity.current.density
    val scroll = rememberUpdatedState(remember(density) { BrowserScroll(density) })
    val state = remember(page) { BrowserPageState(tab, tabs, page, scroll) }
    val folders = remember(store.state) { BookmarkTree(store.state.bookmarkFolders).destinations(null) }
    var saving by remember { mutableStateOf<RowData?>(null) }
    var toolbarHeight by remember { mutableIntStateOf(0) }

    var recent by remember { mutableStateOf(false) }
    var downloads by remember { mutableStateOf(false) }
    var inlinePlayer by remember { mutableStateOf(store.prefs[Settings.inlinePlayer]) }
    var blockAds by remember { mutableStateOf(store.prefs[Settings.blockAds]) }
    val session = remember(page, context) { BrowserSession(context, blockAds, store.prefs, state, media) }
    val web = session.web
    DisposableEffect(web) {
        session.attach(density,
            onIcon = { link, icon -> store.launch { cacheSiteIcon(store.app, link, icon) } },
            onVisit = { link, title -> store.change(CoreCommand.History.visit(link, title)) },
        )
        val setup = store.launch { session.restore(store.userScriptSource()) }
        onDispose { session.dispose(setup) }
    }
    LaunchedEffect(media.generation) {
        var attempts = 0
        while (isActive) {
            delay(if (media.info.optInt("expanded") == 1) 300L else if (attempts++ < 4) 350L else 1200L)
            media.scan(web)
        }
    }
    LaunchedEffect(web, state.url, state.progress == 100, toolbarHeight, state.fullscreen) {
        if (state.progress == 100 && toolbarHeight > 0 && state.fullscreen == null) {
            // Wait for the bar's collapse animation to settle before adjusting scroll range.
            delay(100)
            web.updateToolbarInset(toolbarHeight)
        }
    }
    fun goBack() {
        if (web.canGoBack()) web.goBack() else tabs.select(null)
    }
    BackHandler {
        if (media.info.optInt("expanded") == 1) {
            web.evaluateJavascript("document[Symbol.for('kotolia.inline')]?.collapse()", null)
            media.scan(web)
        } else if (state.fullscreen == null) goBack()
        else {
            state.fullCallback?.onCustomViewHidden()
            state.fullscreen = null
            state.fullCallback = null
        }
    }
    val saved = store.state.bookmarks.any { it.url == state.url }
    Box(Modifier.fillMaxSize()) {
        val expanded = media.info.optInt("expanded") == 1
        if (expanded || state.fullscreen != null) com.siulyn.kotolia.playback.ImmersiveSystemBars()
        val layer = media.info.optInt("layerID")
        val pinch = if (expanded && layer > 0 && media.settings == null && state.fullscreen == null) {
            val levels = rememberScreenLevels(layer)
            DisposableEffect(layer) { onDispose { media.adjustment = null } }
            Modifier.then(if (levels == null) Modifier
                else Modifier.levelDrag(levels, { media.adjustable }) { media.adjustment = it }).fullscreenPinch(layer, { active -> if (!active) media.pinch(web, layer) }) { size, focus, delta, scale ->
                media.pinch(web, layer, scale, focus.x / size.width, focus.y / size.height, delta.x / size.width, delta.y / size.height)
            }
        } else Modifier
        // The page ends above the keyboard, so Chromium can bring its focused field into view. One step spares it a
        // new layout for every frame of the keyboard's movement.
        Box(Modifier.fillMaxSize().then(if (expanded) pinch else Modifier.statusBarsPadding())
            .windowInsetsPadding(WindowInsets.imeAnimationTarget)) {
            AndroidView({ web }, Modifier.fillMaxSize())
            if (layer > 0 && media.info.optBoolean("inlineControls") && !media.blocked) {
                key(layer) { WebPlayerControls(media, web, layer) }
            }
            WebCaptions(store, media, web)
            if (media.capture != null) {
                TextButton({
                    media.transfer?.cancel()
                }, Modifier.align(Alignment.TopEnd).statusBarsPadding(), colors = ButtonDefaults.filledTonalButtonColors()) {
                    Icon(Icons.Rounded.Cancel, stringResource(R.string.cancel))
                    Text(stringResource(R.string.web_save_busy))
                }
            }
            if (expanded) WebOrientation(media)
        }
        // The bar slides away with the page's own field, which often sits near the end of the page.
        val away by animateFloatAsState(if (keyboardOpen()) 1f else 0f, label = "Browser bar")
        if (!expanded) BrowserChrome(
            store, Modifier.align(Alignment.BottomCenter).onSizeChanged { toolbarHeight = it.height }
                .graphicsLayer { translationY = away * size.height },
            state.url, state.compact, state.progress, saved, state.forward, media.found,
            history = { recent = true },
            find = { web.showFindDialog(null, true) },
            share = {
                val intent = android.content.Intent(android.content.Intent.ACTION_SEND).apply {
                    type = "text/plain"
                    putExtra(android.content.Intent.EXTRA_TEXT, state.url)
                }
                context.startActivity(android.content.Intent.createChooser(intent, null))
            },
            downloadCount = store.state.downloads.size,
            openTab = openTab,
            downloads = { downloads = true }, tabCount = tabs.pages.size,
            overview = { tabs.capture(tab, web); switcher = true },
            inlinePlayer = inlinePlayer, togglePlayer = {
                inlinePlayer = !inlinePlayer
                store.prefs.edit { this[Settings.inlinePlayer] = inlinePlayer }
                media.scan(web)
            },
            blockAds = blockAds, toggleAds = {
                blockAds = !blockAds
                store.prefs.edit { this[Settings.blockAds] = blockAds }
                web.settings.setSupportMultipleWindows(blockAds)
                media.scan(web)
            },
            expand = state::expand, back = ::goBack, forward = web::goForward,
            bookmark = {
                if (!saved && folders.isNotEmpty()) saving = obj("url" to state.url, "title" to state.title)
                else store.change(CoreCommand.Bookmarks.toggle(state.url, state.title))
            },
            refresh = {
                if (state.progress in 1..99) {
                    web.stopLoading()
                    state.progress = 0
                } else web.reload()
            },
            showVideo = { media.scan(web); state.showVideo = true },
            engine = store.defaultEngine(), address = { text, engine ->
                val link = store.destination(text, engine)
                if (link != null) {
                    if (videoPattern.containsMatchIn(link)) {
                        media.scan(web, "pause")
                        store.watch(link, android.net.Uri.parse(link).lastPathSegment ?: store.message(R.string.web_video))
                    } else web.loadUrl(link)
                }
                link != null
            },
        )
        state.fullscreen?.let { view -> AndroidView({ view }, Modifier.fillMaxSize().background(Color.Black)) }
    }
    media.settings?.let { settings ->
        key(settings.optInt("id")) {
            WebPlaybackSettings(settings) { action, value -> media.configure(web, settings, action, value) }
        }
    }
    if (switcher) TabSwitcher(tabs) { switcher = false }
    state.linkMenu?.let { href ->
        SoftAlert({ state.linkMenu = null }, text = {
            Column {
                TextButton({ state.linkMenu = null; tabs.open(href) }) { Text(stringResource(R.string.open_tab)) }
                TextButton({ state.linkMenu = null; tabs.open(href, true) }) { Text(stringResource(R.string.background_tab)) }
            }
        }, confirmButton = { TextButton({ state.linkMenu = null }) { Text(stringResource(R.string.cancel)) } })
    }
    if (recent) Surface(Modifier.fillMaxSize()) {
        Box(Modifier.safeDrawingPadding(), contentAlignment = Alignment.Center) {
            ExploreCollection(store, ExplorePage.History, remember { mutableStateOf(null) }) { recent = false }
        }
    }
    if (downloads) {
        var options by remember { mutableStateOf(false) }
        BackHandler { if (options) options = false else downloads = false }
        Surface(Modifier.fillMaxSize()) {
            Column(Modifier.safeDrawingPadding()) {
                Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                    if (options) IconButton({ options = false }) {
                        Icon(Icons.AutoMirrored.Rounded.ArrowBack, stringResource(R.string.back))
                    }
                    Text(stringResource(if (options) R.string.download_settings else R.string.downloads), Modifier.weight(1f),
                        style = MaterialTheme.typography.titleLarge)
                    if (!options) IconButton({ options = true }) {
                        Icon(Icons.Rounded.Tune, stringResource(R.string.download_settings))
                    }
                    TextButton({ downloads = false }) { Text(stringResource(R.string.close)) }
                }
                if (options) DownloadSettings(store) else Downloads(store)
            }
        }
    }
    if (state.showVideo) WebVideoDialog(
        media, web, state.title, store.transfers.map { it.source }.toSet(),
        open = { link, play ->
            state.showVideo = false
            media.open(web, link, state.title, play)
        },
        capture = { media.savePlayback(store, web); state.showVideo = false },
        close = { state.showVideo = false },
    )
    saving?.let { entry ->
        BookmarkDestinationPicker(folders, null, { saving = null }) { folder ->
            store.change(CoreCommand.Bookmarks.save(entry.s("url"), entry.s("title"), folder))
            saving = null
        }
    }
}
