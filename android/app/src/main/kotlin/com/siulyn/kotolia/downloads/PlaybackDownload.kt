package com.siulyn.kotolia.downloads

import android.os.SystemClock
import androidx.compose.runtime.*
import com.siulyn.kotolia.R
import com.siulyn.kotolia.core.checkForUser
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.diagnostics.Diagnostics
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.UUID
import kotlinx.coroutines.*
import org.json.JSONObject

internal class PlaybackDownload(
    val source: String, val title: String, private val position: Long, val key: String, private val autoplay: Boolean,
) {
    val token = UUID.randomUUID().toString()
    val cachedParts = java.util.concurrent.ConcurrentHashMap<String, File>()
    @Volatile var captionManifest: String? = null
    @Volatile var rangeValidator = ""
    var mediaId = ""
    @Volatile var plainTransfer = false
    var onDemand = false
    @Volatile var live = false
    @Volatile var promoted = false
    var registerSave: (suspend () -> Unit)? = null
    var endpoint by mutableStateOf("")
    var finalizing by mutableStateOf(false)
    var bytes by mutableLongStateOf(0L)
    var total by mutableLongStateOf(0L)
    var downloaded by mutableStateOf<List<JSONObject>>(emptyList())
    var segments by mutableIntStateOf(0)
    var count by mutableIntStateOf(0)
    var speed by mutableLongStateOf(0L)
    var completed by mutableStateOf(false)
    var worker: Job? = null
    val received = java.util.concurrent.atomic.AtomicLong()

    suspend fun measure() {
        var time = SystemClock.elapsedRealtime()
        var previous = 0L
        while (true) {
            delay(1000)
            val now = SystemClock.elapsedRealtime()
            val current = received.get()
            speed = (current - previous) * 1000 / (now - time).coerceAtLeast(1)
            previous = current
            time = now
        }
    }

    suspend fun begin(store: LibraryStore, vararg args: Pair<String, Any>) {
        endpoint = store.request("previewOpen", "id" to key, "token" to token, "onDemand" to onDemand, *args).s("url")
        withContext(Dispatchers.Main) {
            val row = store.selected
            if (row?.s("waitingForCache") == token) {
                store.selected = JSONObject(row.toString()).put("preview", endpoint).apply { remove("waitingForCache") }
            }
        }
        if (autoplay) show(store)
    }

    suspend fun show(store: LibraryStore, start: Long = 0) {
        withContext(Dispatchers.Main) {
            if (store.saving !== this@PlaybackDownload || completed || endpoint.isEmpty()) return@withContext
            mediaId = store.request("add", "url" to source, "title" to title, "playOnly" to true).s("id")
            store.reload()
            val item = store.playableMedia.first { it.s("id") == mediaId }
            if (item.s("kind") == "downloaded") {
                store.select(item)
                return@withContext
            }
            if (store.saving !== this@PlaybackDownload) return@withContext
            if (store.selected == null || store.id == mediaId) {
                val row = JSONObject(item.toString()).put("preview", endpoint)
                if (store.id == mediaId) {
                    row.put("position", store.playbackMs)
                    if (store.captionActive) store.cancel()
                } else if (start > 0) row.put("position", start)
                else if (position > 0 && row.optLong("position") == 0L) row.put("position", position)
                store.select(row)
            }
        }
    }

    suspend fun next(store: LibraryStore, done: Int = -1, parallel: Boolean = false): JSONObject {
        var finished = done
        while (true) {
            currentCoroutineContext().ensureActive()
            val save = promoted
            if (save && registerSave != null) {
                withContext(Dispatchers.Main) { registerSave?.invoke() }
                registerSave = null
            }
            val plan = store.request("previewNext", "token" to token, "done" to finished, "save" to save, "wait" to onDemand, "parallel" to parallel)
            if (plan.has("downloaded")) downloaded = plan.list("downloaded")
            if (!plan.optBoolean("idle")) return plan
            finished = -1
            yield()
        }
    }

    suspend fun direct(store: LibraryStore, file: File, ext: String) = withContext(Dispatchers.IO) {
        fun open(from: Long, end: Long) = (URL(source).openConnection() as HttpURLConnection).apply {
            connectTimeout = 15000
            readTimeout = 20000
            setRequestProperty("Range", "bytes=$from-$end")
            setRequestProperty("Accept-Encoding", "identity")
        }
        suspend fun plain() {
            if (onDemand && !promoted) throw CancellationException()
            withContext(Dispatchers.Main) {
                plainTransfer = true
                if (store.selected?.s("waitingForCache") == token)
                    store.selected = JSONObject(store.selected.toString()).apply { remove("waitingForCache") }
                if (promoted) {
                    registerSave?.invoke()
                    registerSave = null
                }
            }
            if (autoplay) withContext(Dispatchers.Main) {
                store.note = store.message(R.string.play_when_downloaded)
            }
            File(file.path + ".ranges").delete()
            store.transfer(source, file, video = this@PlaybackDownload)
        }
        if (File(file.path + ".resume").exists()) return@withContext plain()
        val probe = open(0,0)
        val length: Long
        val validator: String?
        try {
            val header = probe.getHeaderField("Content-Range").orEmpty()
            if (probe.responseCode != 206 || !header.startsWith("bytes 0-0/")) {
                probe.disconnect()
                return@withContext plain()
            }
            length = header.substringAfter('/').toLong()
            validator = probe.getHeaderField("ETag")?.takeUnless { it.startsWith("W/") }
                ?: probe.getHeaderField("Last-Modified")
        } finally {
            probe.disconnect()
        }
        rangeValidator = validator.orEmpty()
        total = length
        begin(store, "length" to length, "ext" to ext, "source" to source, "validator" to validator.orEmpty())
        val chunk = File(file.path + ".block")
        var plan = next(store)
        try {
            while (plan.getInt("index") >= 0) {
                bytes = plan.getLong("cached")
                if (store.saving === this@PlaybackDownload) store.downloadPercent = (bytes * 100 / length).toInt()
                currentCoroutineContext().ensureActive()
                val index = plan.getInt("index")
                val start = index * 1048576L
                val count = minOf(length - start, 1048576L).toInt()
                val end = start + count - 1
                store.playbackTraffic.yieldToPlayer(download = true)
                val request = open(start,end)
                try {
                    if (validator != null) request.setRequestProperty("If-Range", validator)
                    checkForUser(request.responseCode == 206 &&
                        request.getHeaderField("Content-Range") == "bytes $start-$end/$length") {
                        store.message(R.string.video_changed)
                    }
                    request.inputStream.use { input ->
                        chunk.outputStream().use { output ->
                            val buffer = ByteArray(65536)
                            while (true) {
                                ensureActive()
                                val n = input.read(buffer)
                                if (n < 0) break
                                output.write(buffer, 0, n)
                                received.addAndGet(n.toLong())
                            }
                        }
                    }
                } finally {
                    request.disconnect()
                }
                plan = next(store, index)
            }
            bytes = length
            store.downloadPercent = 100
        } finally {
            chunk.delete()
        }
    }
}

internal fun LibraryStore.prepareStream(item: JSONObject): JSONObject {
    val source = item.s("url")
    val inlineLive = item.optBoolean("browserMedia") || item.optBoolean("webLive") && item.s("webCaptionSource").isNotEmpty()
    if (streamCache?.source != source || item.s("kind") != "online_stream" || inlineLive) {
        streamCache?.worker?.cancel()
        streamCache = null
    }
    if (item.s("kind") != "online_stream" || inlineLive) return item
    val ext = downloadableExtension(source) ?: return item
    val shared = listOfNotNull(saving, streamCache).firstOrNull { it.source == source && !it.completed }
    if (shared != null) {
        if (shared.endpoint.isNotEmpty()) return JSONObject(item.toString()).put("preview", shared.endpoint)
        if (!shared.plainTransfer && !shared.finalizing) return JSONObject(item.toString()).put("waitingForCache", shared.token)
        return item
    }
    if (state.list("tasks").any { it.s("url") == source }) return item
    val key = UUID.randomUUID().toString()
    val session = PlaybackDownload(source, item.s("title"), item.optLong("position"), key, false)
    session.onDemand = true
    session.mediaId = item.s("id")
    streamCache = session
    prefs.edit().putString("transientPreview", key).apply()
    runTransfer(session, ext)
    return JSONObject(item.toString()).put("waitingForCache", session.token)
}

internal suspend fun LibraryStore.discardStreamFiles(key: String) = withContext(Dispatchers.IO) {
    if (runCatching { UUID.fromString(key).toString() }.getOrNull() == key) {
        val dir = File(root, "incoming")
        for (suffix in listOf("", ".block", ".ranges", ".resume", ".m3u8", ".m3u8.resume"))
            File(dir, key + suffix).delete()
        File(dir, "$key.parts").deleteRecursively()
    }
}

internal fun LibraryStore.releasePlaybackDownload() {
    val session = saving ?: return
    if (!session.completed) return
    launch {
        request("previewClose", "token" to session.token)
        withContext(Dispatchers.IO) { File(root, "incoming/${session.key}.parts").deleteRecursively() }
        prefs.edit().remove("finishedPreview").apply()
        if (saving === session) saving = null
    }
}

internal fun downloadableExtension(source: String): String? =
    runCatching { URL(source) }.getOrNull()?.takeIf {
        it.protocol in setOf("https", "http") && it.userInfo == null && it.host.isNotEmpty()
    }?.path?.substringAfterLast('.', "")?.lowercase()?.takeIf {
        it in setOf("m3u8", "mp4", "m4v", "mov", "mkv", "webm")
    }

internal fun LibraryStore.downloadVideo(
    source: String, title: String, position: Long = 0, key: String = UUID.randomUUID().toString(), play: Boolean = false,
) {
    saving?.let { active ->
        if (play && active.source == source && !active.completed && active.endpoint.isNotEmpty())
            launch { active.show(this@downloadVideo, position) }
        else note = message(R.string.another_video_is_downloading)
        return
    }
    val ext = downloadableExtension(source)
    if (ext == null) {
        note = message(R.string.stream_only)
        return
    }
    media.find { it.s("kind") == "downloaded" && it.s("url") == source }?.let {
        if (play) select(it) else note = message(R.string.video_already_downloaded)
        return
    }
    streamCache?.takeIf { it.source == source }?.let { stream ->
        if (stream.live) {
            note = message(R.string.stream_only)
            return
        }
        saving = stream
        streamCache = null
        stream.promoted = true
        downloadPercent = 0
        if (!play) note = message(R.string.added_to_downloads)
        else if (stream.endpoint.isNotEmpty()) launch { stream.show(this@downloadVideo, position) }
        return
    }
    val existing = state.list("tasks").find { it.s("url") == source }
    val session = PlaybackDownload(source, title, position, existing?.s("id") ?: key, play)
    if (runCatching { UUID.fromString(session.key).toString() }.getOrNull() != session.key) return
    if (!play) note = message(R.string.added_to_downloads)
    saving = session
    downloadPercent = 0
    runTransfer(session, ext)
}

private fun LibraryStore.runTransfer(session: PlaybackDownload, ext: String) {
    val source = session.source
    val title = session.title
    session.worker = launch {
        val key = session.key
        val meter = CoroutineScope(currentCoroutineContext()).launch { session.measure() }
        val hls = ext == "m3u8"
        val path = "media/$key." + if (hls) "mp4" else ext
        val file = File(root, "incoming/$key")
        suspend fun status(value: String) {
            request("task","id" to key,"url" to source,"title" to title,
                "kind" to if (hls) "hls" else "direct", "status" to value,
                "bytes" to session.bytes, "total" to session.total,
                "segments" to session.segments, "count" to session.count)
        }
        suspend fun register() {
            Diagnostics.event("download.started")
            status("downloading")
            if (prefs.getString("transientPreview", null) == key)
                prefs.edit().remove("transientPreview").apply()
            reload()
        }
        try {
            if (session.onDemand) session.registerSave = { register() } else register()
            if (hls) downloadHls(source, file, session) else session.direct(this, file, ext)
            currentCoroutineContext().ensureActive()
            session.finalizing = true
            withContext(NonCancellable) {
                checkForUser(file.renameTo(File(root,path))) { message(R.string.unable_to_save_video) }
                request("add","url" to source,"path" to path,"title" to title,"preview" to true)
                status("completed")
                if (hls) prefs.edit().putString("finishedPreview", key).apply()
                Diagnostics.event("download.completed")
                session.completed = true
                if (session.endpoint.isEmpty() || selected?.s("preview") != session.endpoint) releasePlaybackDownload()
                note = message(R.string.saved_to_library)
            }
        } catch (e: Exception) {
            withContext(NonCancellable) {
                if (selected?.s("waitingForCache") == session.token)
                    selected = JSONObject(selected.toString()).apply { remove("waitingForCache") }
                if (session.endpoint.isNotEmpty() && selected?.s("preview") == session.endpoint) {
                    if (captionActive) cancel()
                    selected = JSONObject(selected.toString()).put("position", playbackMs).apply { remove("preview") }
                }
                request("previewClose","token" to session.token)
                if (session.onDemand && !session.promoted) {
                    if (streamCache === session) streamCache = null
                    discardStreamFiles(key)
                    if (prefs.getString("transientPreview", null) == key)
                        prefs.edit().remove("transientPreview").apply()
                    return@withContext
                }
                if (!hls && !File(file.path + ".resume").exists() && !File(file.path + ".ranges").exists()) {
                    file.delete()
                    session.bytes = 0L
                }
                Diagnostics.event(if (e is CancellationException) "download.paused" else "download.failed")
                runCatching { status(if (e is CancellationException) "paused" else "failed") }
                saving = null
                if (e is CancellationException) note = message(R.string.download_paused)
            }
            if (!session.onDemand || session.promoted) throw e
        } finally {
            session.registerSave = null
            meter.cancel()
            session.worker = null
            if (!session.onDemand || session.promoted) withContext(NonCancellable) { reload() }
        }
    }
}
