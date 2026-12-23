package com.siulyn.kotolia.browser

import com.siulyn.kotolia.core.Settings
import com.siulyn.kotolia.core.get
import android.annotation.SuppressLint
import android.content.Context
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup.LayoutParams
import android.webkit.*
import androidx.compose.runtime.*
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import com.siulyn.kotolia.diagnostics.Diagnostics
import kotlinx.coroutines.Job

/** Navigation state belongs to the tab and survives replacement of its Android context. */
internal class BrowserPageState(
    val tab: WebTab, val tabs: BrowserTabs, val initial: String, scrollState: State<BrowserScroll>,
) {
    val scroll by scrollState
    var url by mutableStateOf(initial)
    var title by mutableStateOf("")
    var compact by mutableStateOf(false)
    var progress by mutableIntStateOf(0)
    var forward by mutableStateOf(false)
    var showVideo by mutableStateOf(false)
    var linkMenu by mutableStateOf<String?>(null)
    var fullscreen by mutableStateOf<View?>(null)
    var fullCallback by mutableStateOf<WebChromeClient.CustomViewCallback?>(null)

    fun expand() {
        scroll.expand()
        compact = false
    }
}

/** Exactly one set of callbacks, pending restoration and cleanup per WebView. */
@SuppressLint("SetJavaScriptEnabled")
internal class BrowserSession(
    context: Context, blockAds: Boolean, private val prefs: SharedPreferences,
    private val page: BrowserPageState, private val media: WebMedia,
) {
    val web = WebView(context).apply {
        // WRAP_CONTENT can make Chromium resolve viewport-height units to zero.
        layoutParams = LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT)
        settings.setSupportMultipleWindows(blockAds)
        settings.javaScriptEnabled = true
        settings.domStorageEnabled = true
        settings.allowFileAccess = false
        settings.allowContentAccess = false
    }
    private val adHosts = context.assets.open("ad-hosts.txt").bufferedReader().useLines { lines ->
        lines.filter { it.isNotBlank() }.toSet()
    }
    private var disposed = false
    private var restoreY = 0
    private var fallback: String? = null

    fun attach(density: Float, onIcon: (String, Bitmap) -> Unit, onVisit: (String, String) -> Unit) = with(page) {
        web.setOnLongClickListener {
            val hit = web.hitTestResult
            val href = hit.extra
            if (hit.type != WebView.HitTestResult.SRC_ANCHOR_TYPE || href == null ||
                android.net.Uri.parse(href).scheme !in listOf("https", "http")) false
            else { linkMenu = href; true }
        }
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
                if (!disposed && link == url) onIcon(link, icon)
            }

            override fun onProgressChanged(view: WebView, newProgress: Int) {
                progress = newProgress
            }
        }
        web.webViewClient = object : WebViewClient() {
            override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? {
                if (request.isForMainFrame || !prefs[Settings.blockAds]) return null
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
                forward = view.canGoForward()
                showVideo = false
            }

            override fun doUpdateVisitedHistory(view: WebView, link: String, isReload: Boolean) {
                url = link
                tabs.update(tab, link, view.title.orEmpty())
                forward = view.canGoForward()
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
                forward = view.canGoForward()
                if (restoreY > 0) view.post {
                    if (!disposed && view.url == link && restoreY > 0) {
                        view.scrollTo(0, restoreY)
                        restoreY = 0
                    }
                }
                if (link.startsWith("https://") || link.startsWith("http://"))
                    onVisit(link, title)
            }
        }
        installGestures(density)
    }

    @SuppressLint("ClickableViewAccessibility")
    private fun installGestures(density: Float) = with(page) {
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
    }

    fun restore(loader: String?) {
        if (disposed) return
        if (loader != null) {
            if (WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT))
                WebViewCompat.addDocumentStartJavaScript(web, loader, setOf("*"))
            else fallback = loader
        }
        restoreY = page.tab.history.restore(page.initial, web)
    }

    fun dispose(setup: Job) {
        disposed = true
        setup.cancel()
        media.reset()
        page.fullCallback?.onCustomViewHidden()
        if (page.tab in page.tabs.pages) {
            page.tabs.capture(page.tab, web)
            page.tab.history.capture(page.tab.url, web)
        }
        web.stopLoading()
        web.destroy()
    }
}
