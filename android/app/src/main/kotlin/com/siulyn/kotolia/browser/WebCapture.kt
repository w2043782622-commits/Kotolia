package com.siulyn.kotolia.browser

import android.media.MediaMetadataRetriever
import android.util.Base64
import android.webkit.WebView
import com.siulyn.kotolia.AudioCore
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.*
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.UUID
import kotlin.coroutines.resume
import kotlinx.coroutines.*
import org.json.JSONArray
import org.json.JSONObject

/** Pull one bounded chunk at a time. Page scripts never receive a file handle or a native interface. */
internal class WebCapture(private val web: WebView, val source: String, private val kind: String) {
    private val token = UUID.randomUUID().toString()
    private val handle = "document[Symbol.for('kotolia.webPlayer')]?.sessions?.get('$token')"
    private val failed get() = UserFailure(web.context.getString(when (kind) {
        "text" -> R.string.track_unavailable
        "download" -> R.string.web_direct_failed
        else -> R.string.web_capture_failed
    }))

    private suspend fun evaluate(script: String) = withTimeout(8000) {
        suspendCancellableCoroutine<String> { continuation ->
            web.evaluateJavascript(script) { if (continuation.isActive) continuation.resume(it ?: "null") }
        }
    }

    suspend fun start(): String {
        val script = withContext(Dispatchers.IO) { web.context.assets.open("capture.js").bufferedReader().use { it.readText() } }
        if (evaluate("$script(${JSONObject.quote(source)},'$kind','$token')") != "true") throw failed
        if (kind != "audio") return ""
        val format = evaluate("$handle?.read().format").trim('"')
        if (format !in setOf("mp4", "webm")) throw failed
        return format
    }

    fun end(save: Boolean = false) {
        web.evaluateJavascript("$handle?." + (if (save) "stop()" else "cancel()"), null)
    }

    private suspend fun drain(consume: suspend (ByteArray) -> Unit): String {
        var idle = 0
        while (true) {
            val raw = evaluate("$handle?.read()")
            if (raw.length > 270000 || !raw.startsWith("{")) throw failed
            val part = JSONObject(raw)
            if (part.optBoolean("error")) throw failed
            if (part.optBoolean("done")) return part.s("format")
            if (part.has("data")) {
                val bytes = withContext(Dispatchers.Default) { Base64.decode(part.s("data"), Base64.DEFAULT) }
                consume(bytes)
                idle = 0
            } else {
                if (kind in setOf("text", "download") && ++idle > 300) throw failed
                delay(if (kind == "audio") 120L else 35L)
            }
        }
    }

    suspend fun audio(session: String) = drain { bytes ->
        while (true) {
            when (AudioCore.push(session, bytes, bytes.size)) {
                0 -> delay(25)
                1 -> break
                else -> throw failed
            }
        }
    }

    suspend fun text(): String {
        val out = ByteArrayOutputStream()
        try {
            start()
            drain {
                if (out.size() + it.size > 8388608) throw failed
                out.write(it)
            }
            return out.toString("UTF-8")
        } finally { end() }
    }

    suspend fun save(store: LibraryStore, title: String) {
        val temp = File(store.root, "incoming/$token.part")
        var output: File? = null
        try {
            start()
            val file = withContext(Dispatchers.IO) { temp.parentFile?.mkdirs(); temp.outputStream() }
            val format = try {
                drain { bytes -> withContext(Dispatchers.IO) { file.write(bytes) } }
            } finally { withContext(NonCancellable + Dispatchers.IO) { file.close() } }
            if (format !in setOf("webm", "mp4")) throw failed
            val path = "media/$token.$format"
            withContext(Dispatchers.IO) {
                val probe = MediaMetadataRetriever()
                try {
                    probe.setDataSource(temp.absolutePath)
                    if (probe.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_VIDEO) != "yes" ||
                        kind == "record" && probe.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO) != "yes")
                        throw failed
                } finally { probe.release() }
                val destination = File(store.root, path)
                destination.parentFile?.mkdirs()
                if (!temp.renameTo(destination)) throw failed
                output = destination
            }
            withContext(NonCancellable) {
                store.request("add", "title" to title, "path" to path)
                output = null
            }
            store.reload()
            store.note = store.message(R.string.saved_to_library)
        } finally {
            end()
            withContext(NonCancellable + Dispatchers.IO) { temp.delete(); output?.delete() }
        }
    }
}

internal fun WebMedia.attach(store: LibraryStore, web: WebView, source: String, load: (suspend () -> String)? = null) {
    if (source.isEmpty() || blocked || source != info.s("webSource") || store.selected != null || store.busy.isNotEmpty()) {
        store.note = store.message(R.string.wait_for_the_current_task_to_finish)
        return
    }
    val page = web.url ?: return
    val title = web.title ?: store.message(R.string.web_video)
    store.launch {
        val text = load?.invoke()
        if (blocked || source != info.s("webSource") || store.selected != null) return@launch
        val id = store.request("add", "url" to page, "title" to title, "playOnly" to true).s("id")
        if (text != null) {
            val result = store.request("reuseText", "id" to id, "manualTrack" to true,
                "segments" to JSONArray().put(obj("content" to text)))
            checkForUser(result.optBoolean("saved")) { store.message(R.string.track_unavailable) }
        }
        store.reload()
        if (blocked || source != info.s("webSource") || store.selected != null) return@launch
        val item = store.playableMedia.firstOrNull { it.s("id") == id } ?: return@launch
        if (text == null) store.webAudio = WebCapture(web, source, "audio")
        store.select(JSONObject(item.toString()).put("webCaptionSource", source).put("webLive", text == null)
            .put("browserMedia", true))
    }
}

internal fun WebMedia.savePlayback(store: LibraryStore, web: WebView) {
    val source = info.s("webSource")
    if (blocked || capture != null || source.isEmpty()) return
    val session = WebCapture(web, source, "download")
    val title = web.title ?: store.message(R.string.web_video)
    capture = session
    transfer = store.launch {
        try { session.save(store, title) }
        finally { if (capture === session) capture = null }
    }
}
