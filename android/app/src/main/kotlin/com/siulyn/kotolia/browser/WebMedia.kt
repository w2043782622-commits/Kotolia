package com.siulyn.kotolia.browser

import com.siulyn.kotolia.core.CoreCommand
import com.siulyn.kotolia.core.Settings
import com.siulyn.kotolia.core.get
import android.net.Uri
import android.webkit.WebView
import androidx.compose.runtime.*
import com.siulyn.kotolia.R
import com.siulyn.kotolia.playback.ScreenDirection
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.*
import com.siulyn.kotolia.downloads.downloadVideo
import org.json.JSONObject

/** Discovery results belong to one document and cannot cross a navigation. */
internal class WebMedia(private val store: LibraryStore) {
    private val scanner = store.app.assets.open("media.js").bufferedReader().use { it.readText() }
    private val inline = store.app.assets.open("inline.js").bufferedReader().use { it.readText() }
    var settings by mutableStateOf<JSONObject?>(null)
        private set
    var rotationAvailable = true
    /** Whether a vertical drag may change brightness or volume right now, as told by the page. */
    var adjustable = false
    var adjustment by mutableStateOf<Pair<Boolean, Float>?>(null)
    val rotation: JSONObject?
        get() = info.optJSONObject("rotation")?.takeIf {
            !blocked && info.optInt("expanded") == 1 && info.optBoolean("inlineControls") && it.s("ticket") == ticket
        }
    var capture by mutableStateOf<WebCapture?>(null)
    var transfer: kotlinx.coroutines.Job? = null
    var prompt by mutableStateOf("")
    private var addedSource = ""
    private var addedID = ""
    private var ticket = java.util.UUID.randomUUID().toString()
    private var controlKey = java.util.UUID.randomUUID().toString()
    var generation by mutableIntStateOf(0)
        private set
    var links by mutableStateOf(emptyList<String>())
        private set
    var blocked by mutableStateOf(false)
        private set
    var info by mutableStateOf(JSONObject())
        private set
    val found get() = links.isNotEmpty() || info.optBoolean("player") || info.list("subtitles").isNotEmpty()

    fun reset() {
        transfer?.cancel()
        capture = null
        generation++
        settings = null
        prompt = ""
        if (store.webCaptionSource.isNotEmpty()) store.close()
        ticket = java.util.UUID.randomUUID().toString()
        controlKey = java.util.UUID.randomUUID().toString()
        links = emptyList()
        info = JSONObject()
        blocked = false
    }

    fun pinch(web: WebView, id: Int, vararg delta: Float) {
        if (blocked || info.optInt("layerID") != id || delta.any { !it.isFinite() }) return
        val args = if (delta.isEmpty()) "" else delta.joinToString(",", prefix = ",")
        web.evaluateJavascript("document[Symbol.for('kotolia.inline')]?.pinch($id,'$controlKey'$args)", null)
    }

    fun configure(web: WebView, menu: JSONObject, action: String, value: Number) {
        if (menu !== settings || blocked || menu.s("ticket") != ticket) return
        val epoch = generation
        val finish = action in listOf("generate", "stop", "save")
        if (action == "close" || finish) settings = null
        val script = "document[Symbol.for('kotolia.inline')]?.configure(${menu.optInt("id")},${JSONObject.quote(action)},$value,'$controlKey')"
        web.evaluateJavascript(script) { result ->
            if (epoch != generation) return@evaluateJavascript
            if (finish) scan(web)
            if (action == "speed" && result != "true") {
                settings = null
                web.evaluateJavascript("document[Symbol.for('kotolia.inline')]?.configure(${menu.optInt("id")},'close',0,'$controlKey')", null)
                store.note = store.message(R.string.unsupported_web_speed)
            }
        }
    }

    fun scan(web: WebView, action: String = "", rate: Float? = null) {
        val epoch = generation
        val host = Uri.parse(web.url ?: return).host?.lowercase().orEmpty()
        val script = if (action.isEmpty()) adapterFor(store.prefs, host) else ""
        val input = obj("blockAds" to store.prefs[Settings.blockAds],
            "fastLabel" to store.message(R.string.fast_forwarding),
            "playLabel" to store.message(R.string.playing), "holdSpeed" to store.holdSpeed,
            "action" to action, "host" to host, "script" to script)
        if (rate != null) input.put("rate", rate.toDouble())
        if (action.isEmpty() && store.prefs[Settings.inlinePlayer]) {
            val source = info.s("source")
            val captions = if (source.isNotEmpty() && store.webCaptionSource == source)
                store.subtitleSnapshot.webRanges else null
            val cached = store.transfers.find { it.source == source }?.downloaded.orEmpty()
            input.put("ui", obj("captionRanges" to (captions ?: org.json.JSONArray()),
                "downloaded" to org.json.JSONArray(cached), "ticket" to ticket, "controlKey" to controlKey, "hold" to store.holdSpeed,
                "android" to true, "nativePinch" to true, "rotationAvailable" to rotationAvailable,
                "defaultDirection" to ScreenDirection.saved(store.prefs).id,
                "orientation" to store.message(R.string.rotate_screen),
                "lock" to store.message(R.string.lock_rotation), "unlock" to store.message(R.string.unlock_rotation),
                "saved" to store.media.any { it.s("url") == info.s("source") && it.s("url").isNotEmpty() ||
                    addedSource == info.s("source") && it.s("id") == addedID },
                "active" to (store.webCaptionSource.isNotEmpty()),
                "stop" to store.message(R.string.stop),
                "exit" to store.message(R.string.exit_full_screen),
                "swipe" to store.prefs[Settings.swipeToSeek],
                "play" to store.message(R.string.play_or_pause), "sound" to store.message(R.string.mute),
                "unmute" to store.message(R.string.unmute), "download" to store.message(R.string.download),
                "position" to store.message(R.string.playback_position), "rate" to store.message(R.string.playback_speed),
                "cc" to store.message(R.string.subtitles), "full" to store.message(R.string.full_screen),
                "create" to store.message(R.string.create_subtitles), "show" to store.message(R.string.show_subtitles),
                "hide" to store.message(R.string.hide_subtitles), "more" to store.message(R.string.more),
                "back" to store.message(R.string.back_10_seconds), "forward" to store.message(R.string.forward_10_seconds)))
        }
        web.evaluateJavascript("$scanner($input,$inline)") { raw ->
            if (epoch != generation) return@evaluateJavascript
            runCatching {
                val result = JSONObject(raw)
                applyScan(web, result, host, action, keepPrevious = script.isEmpty())
            }
        }
    }

    private fun applyScan(web: WebView, result: RowData, host: String, action: String, keepPrevious: Boolean) {
        blocked = blocked || result.optBoolean("blocked")
        if (blocked) links = emptyList()
        else if (action.isEmpty()) {
            val list = result.getJSONArray("links")
            val found = (0 until list.length()).map { list.getString(it) }.filter {
                it.length < 8192 && videoPattern.containsMatchIn(it) && runCatching { store.address(it) }.isSuccess
            }
            links = (if (keepPrevious) found + links else found).distinct().take(32)
        }
        if (action.isEmpty()) {
            store.playbackTraffic.update(result.optBoolean("needsBuffer"))
            info = result
            if (blocked || !result.optBoolean("inlineControls") || !store.prefs[Settings.inlinePlayer]) {
                settings = null
            } else {
                val id = result.optInt("settingsID")
                if (settings?.optInt("id") != id) settings = null
                result.optJSONObject("inlineSettings")?.takeIf {
                    id > 0 && it.optInt("id") == id && it.s("ticket") == ticket
                }?.let { settings = it }
            }
            web.isHapticFeedbackEnabled = !result.optBoolean("inlineControls")
            val source = result.s("source")
            if (source != prompt || blocked || !result.optBoolean("inlineControls")) prompt = ""
            val matches = if (store.selectedMedia?.browserMedia == true)
                result.s("webSource") == store.webCaptionSource
            else store.webCaptionSource == source && result.optBoolean("inlineControls")
            if (store.webCaptionSource.isNotEmpty() && (blocked || !matches)) store.close()
            if (!blocked && result.has("inlineIntent") && source in links &&
                store.prefs[Settings.inlinePlayer]) {
                val intent = InlineVideoAction.decode(result, ticket, source)
                if (intent != null) handleInlineAction(web, source, host, intent)
            }
        }
        if (action == "speed" && result.optBoolean("rateError"))
            store.note = store.message(R.string.unsupported_web_speed)
    }

    private fun handleInlineAction(web: WebView, source: String, host: String, action: InlineVideoAction) {
        when (action) {
            InlineVideoAction.Generate -> if (store.selectedMedia == null) prompt = source
            InlineVideoAction.Stop -> if (store.webCaptionSource == source) store.close()
            InlineVideoAction.Download -> if (store.transfers.none { it.source == source }) {
                open(web, source, web.title ?: host, false)
            }
            is InlineVideoAction.Save -> {
                val title = web.title ?: host
                val page = web.url.orEmpty()
                store.launch {
                    val id = store.saveInlineVideo(source, title, page, action)
                    addedSource = source
                    addedID = id
                    store.note = store.message(R.string.saved_to_library)
                }
            }
        }
    }

    fun open(web: WebView, link: String, title: String, play: Boolean) {
        if (blocked || link !in links) return
        val at = if (info.s("source") == link) info.optLong("time") else 0L
        if (play) scan(web, "pause")
        val active = store.transfers.find { it.source == link }
        if (!play && info.s("source") == link && active == null) {
            val page = web.url.orEmpty()
            val video = info.s("videoKey")
            store.launch {
                val id = store.request(CoreCommand.addPlayable(link, title, page, video)).s("id")
                if (store.media.any { it.s("id") == id && it.s("kind") == "downloaded" })
                    store.note = store.message(R.string.video_already_downloaded)
                else store.downloadVideo(link, title, at, streamId = id)
            }
        } else if (!play || active != null && active.endpoint.isNotEmpty() && !active.finalizing)
            store.downloadVideo(link, title, at, play = play)
        else store.watch(link, title, at, web.url.orEmpty(), if (info.s("source") == link) info.s("videoKey") else "",
            if (info.s("source") == link) info.optJSONArray("subtitles") else null)
    }
}
