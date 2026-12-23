package com.siulyn.kotolia.browser

import android.annotation.SuppressLint
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import com.siulyn.kotolia.settings.userScriptSource
import android.graphics.Bitmap
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup.LayoutParams
import android.webkit.*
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
import com.siulyn.kotolia.diagnostics.Diagnostics
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import com.siulyn.kotolia.shared.SoftAlert
import com.siulyn.kotolia.shared.keyboardOpen

@SuppressLint("SetJavaScriptEnabled", "ClickableViewAccessibility")
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun Browser(store: LibraryStore, tab: WebTab, openTab: (Int) -> Unit) {
    val context = LocalContext.current
    val tabs = store.tabs
    val page = remember(tab) { tab.url }
    val history = tab.history
    var switcher by remember { mutableStateOf(false) }
    var linkMenu by remember { mutableStateOf<String?>(null) }
    val media = remember(page) { WebMedia(store) }
    val density = LocalDensity.current.density
    val scroll by rememberUpdatedState(remember(density) { BrowserScroll(density) })
    val folders = remember(store.state) { BookmarkTree(store.state.list("bookmarkFolders")).destinations(null) }
    var saving by remember { mutableStateOf<RowData?>(null) }
    var url by remember(page) { mutableStateOf(page) }
    var title by remember(page) { mutableStateOf("") }
    var compact by remember(page) { mutableStateOf(false) }
    var progress by remember { mutableIntStateOf(0) }
    var forward by remember { mutableStateOf(false) }
    var showVideo by remember { mutableStateOf(false) }
    var fullscreen by remember { mutableStateOf<View?>(null) }
    var fullCallback by remember { mutableStateOf<WebChromeClient.CustomViewCallback?>(null) }
    var toolbarHeight by remember { mutableIntStateOf(0) }

    var recent by remember { mutableStateOf(false) }
    var downloads by remember { mutableStateOf(false) }
    var inlinePlayer by remember { mutableStateOf(store.prefs.getBoolean("inlinePlayer", true)) }
    var blockAds by remember { mutableStateOf(store.prefs.getBoolean("blockAds", false)) }
    val web = remember(page, context) {
        WebView(context).apply {
            // WRAP_CONTENT can make Chromium resolve viewport-height units to zero.
            layoutParams = LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT)
            settings.setSupportMultipleWindows(blockAds)
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.allowFileAccess = false
            settings.allowContentAccess = false
        }
    }
    fun expand() {
        scroll.expand()
        compact = false
    }
    fun updateHistory(view: WebView) {
        forward = view.canGoForward()
    }
    val adHosts = remember(context) {
        context.assets.open("ad-hosts.txt").bufferedReader().useLines { lines ->
            lines.filter { it.isNotBlank() }.toSet()
        }
    }
    DisposableEffect(web) {
        web.setOnLongClickListener {
            val hit = web.hitTestResult
            val href = hit.extra
            if (hit.type != WebView.HitTestResult.SRC_ANCHOR_TYPE || href == null ||
                android.net.Uri.parse(href).scheme !in listOf("https", "http")) false
            else { linkMenu = href; true }
        }
        var restoreY = 0
        var disposed = false
        var fallback: String? = null
        web.webChromeClient = object : WebChromeClient() {
            override fun onShowCustomView(view: View, callback: CustomViewCallback) {
                fullscreen = view
                fullCallback = callback
            }

            override fun onHideCustomView() {
                fullscreen = null
                fullCallback = null
            }

            override fun onReceivedIcon(view: WebView, icon: Bitmap) {
                val link = view.url ?: return
                if (!disposed && link == url) store.launch { cacheSiteIcon(store.app, link, icon) }
            }

            override fun onProgressChanged(view: WebView, newProgress: Int) {
                progress = newProgress
            }
        }
        web.webViewClient = object : WebViewClient() {
            override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? {
                if (request.isForMainFrame || !store.prefs.getBoolean("blockAds", false)) return null
                val host = request.url.host?.lowercase() ?: return null
                if (adHosts.none { host == it || host.endsWith(".$it") }) return null
                return WebResourceResponse("text/plain", "UTF-8", 204, "No Content", emptyMap(), null)
            }

            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest) =
                request.url.scheme !in listOf("http", "https") || request.url.userInfo != null

            override fun onPageStarted(view: WebView, newUrl: String, favicon: Bitmap?) {
                Diagnostics.event("browser.started")
                url = newUrl
                title = newUrl
                media.reset()
                expand()
                updateHistory(view)
                showVideo = false
            }

            override fun doUpdateVisitedHistory(view: WebView, link: String, isReload: Boolean) {
                url = link
                tabs.update(tab, link, view.title.orEmpty())
                updateHistory(view)
            }

            override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
                if (request.isForMainFrame) Diagnostics.event("browser.failed", error.errorCode)
                super.onReceivedError(view, request, error)
            }

            override fun onPageCommitVisible(view: WebView, url: String) {
                if (!disposed && view.url == url) media.scan(view)
            }

            override fun onPageFinished(view: WebView, link: String) {
                if (disposed || view.url != link) return
                fallback?.let { view.evaluateJavascript(it, null) }
                Diagnostics.event("browser.loaded")
                url = link
                title = view.title ?: link
                tabs.update(tab, link, title)
                updateHistory(view)
                if (restoreY > 0) view.post {
                    if (!disposed && view.url == link && restoreY > 0) {
                        view.scrollTo(0, restoreY)
                        restoreY = 0
                    }
                }
                if (link.startsWith("https://") || link.startsWith("http://"))
                    store.change("visit", "url" to link, "title" to title)
            }
        }
        var edgeStart: Pair<Float, Float>? = null
        web.setOnTouchListener { _, event ->
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    edgeStart = if (event.x <= 20 * density && !web.canGoBack() &&
                        fullscreen == null && media.info.optInt("expanded") != 1) event.x to event.y else null
                    restoreY = 0
                    scroll.endDrag()
                }
                MotionEvent.ACTION_MOVE -> if (event.pointerCount == 1) scroll.beginDrag()
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL, MotionEvent.ACTION_POINTER_DOWN -> {
                    scroll.endDrag()
                    val start = edgeStart
                    edgeStart = null
                    if (start != null && event.actionMasked == MotionEvent.ACTION_UP && !web.canGoBack() &&
                        event.x - start.first > maxOf(64 * density, 1.5f * kotlin.math.abs(event.y - start.second))) {
                        tabs.select(null)
                        return@setOnTouchListener true
                    }
                }
            }
            false
        }
        web.setOnScrollChangeListener { _, _, y, _, old -> compact = scroll.moved(y, old) }
        val setup = store.launch {
            val loader = store.userScriptSource()
            if (disposed) return@launch
            if (loader != null) {
                if (WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT))
                    WebViewCompat.addDocumentStartJavaScript(web, loader, setOf("*"))
                else fallback = loader
            }
            restoreY = history.restore(page, web)
        }
        onDispose {
            disposed = true
            setup.cancel()
            media.reset()
            fullCallback?.onCustomViewHidden()
            if (tab in tabs.pages) {
                tabs.capture(tab, web)
                history.capture(tab.url, web)
            }
            web.stopLoading()
            web.destroy()
        }
    }
    LaunchedEffect(media.generation) {
        var attempts = 0
        while (isActive) {
            delay(if (media.info.optInt("expanded") == 1) 300L else if (attempts++ < 4) 350L else 1200L)
            media.scan(web)
        }
    }
    LaunchedEffect(web, url, progress == 100, toolbarHeight, fullscreen) {
        if (progress == 100 && toolbarHeight > 0 && fullscreen == null) {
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
        } else if (fullscreen == null) goBack()
        else {
            fullCallback?.onCustomViewHidden()
            fullscreen = null
            fullCallback = null
        }
    }
    val saved = store.state.list("bookmarks").any { it.s("url") == url }
    Box(Modifier.fillMaxSize()) {
        val expanded = media.info.optInt("expanded") == 1
        if (expanded || fullscreen != null) com.siulyn.kotolia.playback.ImmersiveSystemBars()
        val layer = media.info.optInt("layerID")
        val pinch = if (expanded && layer > 0 && media.settings == null && fullscreen == null) {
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
            url, compact, progress, saved, forward, media.found,
            history = { recent = true },
            find = { web.showFindDialog(null, true) },
            share = {
                val intent = android.content.Intent(android.content.Intent.ACTION_SEND).apply {
                    type = "text/plain"
                    putExtra(android.content.Intent.EXTRA_TEXT, url)
                }
                context.startActivity(android.content.Intent.createChooser(intent, null))
            },
            downloadCount = store.state.list("tasks").size,
            openTab = openTab,
            downloads = { downloads = true }, tabCount = tabs.pages.size,
            overview = { tabs.capture(tab, web); switcher = true },
            inlinePlayer = inlinePlayer, togglePlayer = {
                inlinePlayer = !inlinePlayer
                store.prefs.edit().putBoolean("inlinePlayer", inlinePlayer).apply()
                media.scan(web)
            },
            blockAds = blockAds, toggleAds = {
                blockAds = !blockAds
                store.prefs.edit().putBoolean("blockAds", blockAds).apply()
                web.settings.setSupportMultipleWindows(blockAds)
                media.scan(web)
            },
            expand = ::expand, back = ::goBack, forward = web::goForward,
            bookmark = {
                if (!saved && folders.isNotEmpty()) saving = obj("url" to url, "title" to title)
                else store.change("bookmark", "url" to url, "title" to title)
            },
            refresh = {
                if (progress in 1..99) {
                    web.stopLoading()
                    progress = 0
                } else web.reload()
            },
            showVideo = { media.scan(web); showVideo = true },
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
        fullscreen?.let { view -> AndroidView({ view }, Modifier.fillMaxSize().background(Color.Black)) }
    }
    media.settings?.let { settings ->
        key(settings.optInt("id")) {
            WebPlaybackSettings(settings) { action, value -> media.configure(web, settings, action, value) }
        }
    }
    if (switcher) TabSwitcher(tabs) { switcher = false }
    linkMenu?.let { href ->
        SoftAlert({ linkMenu = null }, text = {
            Column {
                TextButton({ linkMenu = null; tabs.open(href) }) { Text(stringResource(R.string.open_tab)) }
                TextButton({ linkMenu = null; tabs.open(href, true) }) { Text(stringResource(R.string.background_tab)) }
            }
        }, confirmButton = { TextButton({ linkMenu = null }) { Text(stringResource(R.string.cancel)) } })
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
    if (showVideo) WebVideoDialog(
        media, web, title, store.transfers.map { it.source }.toSet(),
        open = { link, play ->
            showVideo = false
            media.open(web, link, title, play)
        },
        capture = { media.savePlayback(store, web); showVideo = false },
        close = { showVideo = false },
    )
    saving?.let { entry ->
        BookmarkDestinationPicker(folders, null, { saving = null }) { folder ->
            store.change("saveBookmark", "url" to entry.s("url"), "title" to entry.s("title"), "folder" to folder)
            saving = null
        }
    }
}
