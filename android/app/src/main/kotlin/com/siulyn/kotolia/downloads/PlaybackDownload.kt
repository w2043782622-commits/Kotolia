package com.siulyn.kotolia.downloads

import android.os.SystemClock
import androidx.compose.runtime.*
import com.siulyn.kotolia.R
import com.siulyn.kotolia.library.remoteTransfer
import com.siulyn.kotolia.library.serverError
import com.siulyn.kotolia.core.UserFailure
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
    val source: String, val title: String, private val position: Long, val key: String,
) {
    private var requestedStart = 0L
    private var opening = false
    var queued by mutableStateOf(false)
    val admission = CompletableDeferred<Unit>()
    val budget = DownloadBudget()
    val token = UUID.randomUUID().toString()
    val cachedParts = java.util.concurrent.ConcurrentHashMap<String, File>()
    @Volatile var captionManifest: String? = null
    @Volatile var rangeValidator = ""
    var mediaId = ""
    var plainTransfer by mutableStateOf(false)
    var onDemand = false
    @Volatile var live = false
    @Volatile var promoted = false
    // A playback cache becomes a background producer when saved. The core
    // marks individual player reads separately from speculative prefetch.
    val streaming get() = onDemand && !promoted
    fun startingPlayback(store: LibraryStore) =
        streaming || (!plainTransfer && endpoint.isEmpty() &&
            (store.pendingPlayback == token || store.selected?.s("waitingForCache") == token))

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
    val percent get() = when {
        completed -> 100
        count > 0 -> segments * 100 / count
        total > 0 -> (bytes * 100 / total).toInt().coerceIn(0, 100)
        else -> 0
    }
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
        val url = store.request("previewOpen", "id" to key, "token" to token, "onDemand" to onDemand, *args).s("url")
        withContext(Dispatchers.Main) {
            endpoint = url
            val row = store.selected
            if (row?.s("waitingForCache") == token) {
                store.selected = JSONObject(row.toString()).put("preview", endpoint).apply { remove("waitingForCache") }
            }
            if (store.pendingPlayback == token) requestPlay(store, requestedStart)
        }
    }

    fun requestPlay(store: LibraryStore, start: Long) {
        store.pendingPlayback = token
        requestedStart = start
        if (plainTransfer) {
            store.pendingPlayback = null
            store.note = store.message(R.string.play_when_downloaded)
            return
        }
        // Opening a player must never fail the transfer or block its producer.
        if (endpoint.isEmpty() || opening) return
        opening = true
        store.launch {
            try { show(store) } finally { opening = false }
        }
    }

    private suspend fun show(store: LibraryStore) {
        if (store.pendingPlayback != token || this !in store.transfers) return
        if (store.selected?.s("preview") == endpoint) {
            store.pendingPlayback = null
            if (store.webCaptionSource.isNotEmpty()) store.select(JSONObject(store.selected.toString()).apply {
                remove("webCaptionSource")
            })
            return
        }
        if (mediaId.isEmpty()) mediaId = store.request("add", "url" to source, "title" to title, "playOnly" to true).s("id")
        store.reload()
        if (store.pendingPlayback != token || this !in store.transfers) return
        val item = store.playableMedia.first { it.s("id") == mediaId }
        val row = JSONObject(item.toString())
        if (item.s("kind") == "online_stream") row.put("preview", endpoint)
        if (store.id == mediaId) row.put("position", store.playbackMs)
        else if (requestedStart > 0) row.put("position", requestedStart)
        else if (position > 0 && row.optLong("position") == 0L) row.put("position", position)
        store.select(row)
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
            val plan = store.request("previewNext", "token" to token, "done" to finished, "save" to save, "wait" to onDemand, "parallel" to parallel,
                "connections" to if (budget.limited || store.playbackTraffic.lowBuffer) 1 else store.segmentLimit)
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
                if (store.pendingPlayback == token) requestPlay(store, requestedStart)
            }
            File(file.path + ".ranges").delete()
            store.transfer(source, file, video = this@PlaybackDownload)
        }
        if (File(file.path + ".resume").exists()) return@withContext plain()
        val probe = budget.run(playback = startingPlayback(store)) {
            val request = open(0, 0)
            try {
                request.checkThrottle()
                val header = request.getHeaderField("Content-Range").orEmpty()
                if (request.responseCode == 206 && header.startsWith("bytes 0-0/")) {
                    val validator = request.getHeaderField("ETag")?.takeUnless { it.startsWith("W/") }
                        ?: request.getHeaderField("Last-Modified")
                    header.substringAfter('/').toLong() to validator
                } else null
            } finally {
                request.disconnect()
            }
        } ?: return@withContext plain()
        val (length, validator) = probe
        rangeValidator = validator.orEmpty()
        total = length
        begin(store, "length" to length, "ext" to ext, "source" to source, "validator" to rangeValidator)
        fetchRanges(store, file, length, parallel = true) { start, count, chunk ->
            val end = start + count - 1
            val request = open(start, end)
            try {
                if (validator != null) request.setRequestProperty("If-Range", validator)
                request.checkThrottle()
                checkForUser(request.responseCode == 206 &&
                    request.getHeaderField("Content-Range") == "bytes $start-$end/$length") {
                    store.message(R.string.video_changed)
                }
                request.inputStream.use { input ->
                    chunk.outputStream().use { output ->
                        val buffer = ByteArray(65536)
                        var remaining = count
                        while (true) {
                            currentCoroutineContext().ensureActive()
                            val n = input.read(buffer)
                            if (n < 0) break
                            remaining -= n
                            checkForUser(remaining >= 0) { store.message(R.string.file_size_mismatch) }
                            output.write(buffer, 0, n)
                            received.addAndGet(n.toLong())
                        }
                        checkForUser(remaining == 0) { store.message(R.string.resume_incomplete_file) }
                    }
                }
            } finally {
                request.disconnect()
            }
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
    val shared = (transfers + listOfNotNull(streamCache)).firstOrNull { (it.source == source || (it.mediaId.isNotEmpty() && it.mediaId == item.s("id"))) && !it.completed && !it.queued }
    if (shared != null) {
        if (shared.mediaId.isEmpty()) shared.mediaId = item.s("id")
        if (shared.endpoint.isNotEmpty()) return JSONObject(item.toString()).put("preview", shared.endpoint).apply {
            remove("waitingForCache")
        }
        if (!shared.plainTransfer && !shared.finalizing) return JSONObject(item.toString()).put("waitingForCache", shared.token)
        return item
    }
    if (!source.startsWith("nas://") && state.list("tasks").any { it.s("url") == source }) return item
    val key = UUID.randomUUID().toString()
    val session = PlaybackDownload(source, item.s("title"), item.optLong("position"), key)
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
        File(dir, "$key.blocks").deleteRecursively()
    }
}

internal fun LibraryStore.releasePlaybackDownload(completed: PlaybackDownload? = saving) {
    val session = completed ?: return
    if (!session.completed || !transfers.remove(session)) return
    launch {
        request("previewClose", "token" to session.token)
        withContext(Dispatchers.IO) { File(root, "incoming/${session.key}.parts").deleteRecursively() }
        if (prefs.getString("finishedPreview", null) == session.key)
            prefs.edit().remove("finishedPreview").apply()
    }
}

internal fun downloadableExtension(source: String): String? =
    if (source.startsWith("nas://")) source.substringAfterLast('.').takeIf {
        it in setOf("mp4", "m4v", "mov", "mkv", "webm")
    } else runCatching { URL(source) }.getOrNull()?.takeIf {
        it.protocol in setOf("https", "http") && it.userInfo == null && it.host.isNotEmpty()
    }?.path?.substringAfterLast('.', "")?.lowercase()?.takeIf {
        it in setOf("m3u8", "mp4", "m4v", "mov", "mkv", "webm")
    }

internal fun LibraryStore.startQueuedDownloads() {
    for (session in transfers.toList()) {
        if (!canDownload) break
        if (session.queued && session.worker?.isCancelled != true) {
            session.queued = false
            session.admission.complete(Unit)
        }
    }
}

internal fun LibraryStore.downloadVideo(
    source: String, title: String, position: Long = 0, key: String = UUID.randomUUID().toString(), play: Boolean = false,
    streamId: String = "",
) {
    transfers.find { it.key == key || it.source == source || (streamId.isNotEmpty() && it.mediaId == streamId) }?.let { active ->
        if (active.queued) note = message(R.string.download_queued)
        else if (play) active.requestPlay(this, position)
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
    // Resume a paused NAS task with its checkpoint instead of promoting
    // an independent playback cache into a second download.
    val existing = state.list("tasks").find { it.s("url") == source }
    streamCache?.takeIf { canDownload && (it.source == source || (streamId.isNotEmpty() && it.mediaId == streamId)) && (existing == null || it.key == existing.s("id")) }?.let { stream ->
        if (stream.live) {
            note = message(R.string.stream_only)
            return
        }
        transfers.add(stream)
        streamCache = null
        stream.promoted = true
        if (!play) note = message(R.string.added_to_downloads)
        else stream.requestPlay(this, position)
        return
    }
    val session = PlaybackDownload(source, title, position, existing?.s("id") ?: key)
    session.mediaId = streamId
    if (runCatching { UUID.fromString(session.key).toString() }.getOrNull() != session.key) return
    session.queued = !canDownload
    if (session.queued) {
        session.bytes = existing?.optLong("downloaded_bytes") ?: 0
        session.total = existing?.optLong("total_bytes") ?: 0
        session.segments = existing?.optInt("completed_segments") ?: 0
        session.count = existing?.optInt("total_segments") ?: 0
        note = message(R.string.download_queued)
    } else if (!play) note = message(R.string.added_to_downloads)
    transfers.add(session)
    if (play && !session.queued) session.requestPlay(this, position)
    runTransfer(session, ext)
}

private fun LibraryStore.runTransfer(session: PlaybackDownload, ext: String) {
    val source = session.source
    val title = session.title
    session.worker = launch {
        val key = session.key
        var meter: Job? = null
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
            if (session.queued) {
                status("queued")
                reload()
                session.admission.await()
                currentCoroutineContext().ensureActive()
            }
            meter = CoroutineScope(currentCoroutineContext()).launch { session.measure() }
            if (session.onDemand) session.registerSave = { register() } else register()
            when {
                source.startsWith("nas://") -> remoteTransfer(session, file, ext)
                hls -> downloadHls(source, file, session)
                else -> session.direct(this, file, ext)
            }
            currentCoroutineContext().ensureActive()
            session.finalizing = true
            withContext(NonCancellable) {
                checkForUser(file.renameTo(File(root,path))) { message(R.string.unable_to_save_video) }
                val saved = request("add","url" to source,"path" to path,"title" to title,"preview" to true,
                    "streamId" to session.mediaId)
                status("completed")
                Diagnostics.event("download.completed")
                session.completed = true
                session.mediaId = saved.s("id")
                if (session.endpoint.isEmpty() || selected?.s("preview") != session.endpoint) releasePlaybackDownload(session)
                else if (hls) prefs.edit().putString("finishedPreview", key).apply()
                note = message(R.string.saved_to_library)
            }
        } catch (e: Exception) {
            withContext(NonCancellable) {
                if (pendingPlayback == session.token) pendingPlayback = null
                if (selected?.s("waitingForCache") == session.token)
                    selected = JSONObject(selected.toString()).apply { remove("waitingForCache") }
                if (session.endpoint.isNotEmpty() && selected?.s("preview") == session.endpoint) {
                    selected = JSONObject(selected.toString()).put("position", playbackMs).apply { remove("preview") }
                }
                request("previewClose","token" to session.token)
                if (session.onDemand && !session.promoted) {
                    if (source.startsWith("nas://") && streamCache === session && e !is CancellationException) {
                        if (selected?.s("url") == source) close()
                        note = message(serverError(e))
                    }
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
                transfers.remove(session)
                if (e is CancellationException) note = message(R.string.download_paused)
            }
            if (!session.onDemand || session.promoted) {
                if (e is DownloadThrottle) throw UserFailure(message(R.string.download_failed))
                throw e
            }
        } finally {
            session.registerSave = null
            meter?.cancel()
            startQueuedDownloads()
            session.worker = null
            if (!session.onDemand || session.promoted) withContext(NonCancellable) {
                reload()
                if (session.completed && pendingPlayback == session.token)
                    media.firstOrNull { it.s("id") == session.mediaId }?.let { select(it) }
            }
        }
    }
}
