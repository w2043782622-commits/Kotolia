package com.siulyn.kotolia.subtitles

import androidx.compose.runtime.*
import com.siulyn.kotolia.AudioCore
import com.siulyn.kotolia.R
import com.siulyn.kotolia.core.CoreFailure
import com.siulyn.kotolia.core.UserFailure
import com.siulyn.kotolia.core.checkForUser
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.cloud.followCloud
import com.siulyn.kotolia.cloud.translateRegenerated
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.address
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.downloads.transfer
import com.siulyn.kotolia.models.translationContext
import com.siulyn.kotolia.models.installMissingModels
import com.siulyn.kotolia.models.modelId
import com.siulyn.kotolia.models.preferredStyle
import com.siulyn.kotolia.models.captionSplit
import java.io.File
import org.json.JSONArray
import java.net.HttpURLConnection
import java.net.URL
import java.util.UUID
import java.util.concurrent.atomic.AtomicReference
import kotlinx.coroutines.*

internal fun retryableCaptionError(error: Exception) =
    (error as? CoreFailure)?.code == "audio_decode_failed" ||
        error is java.io.IOException && error !is javax.net.ssl.SSLException &&
        error !is java.net.ProtocolException && error !is java.io.FileNotFoundException

internal fun checkCaptionResponse(code: Int) {
    if (code == 408 || code == 429 || code in 500..599) throw java.io.IOException("Temporary audio failure")
}

private fun URL.relative(store: LibraryStore, link: String): URL {
    val result = URL(this, link)
    checkForUser(
        result.userInfo == null &&
            (result.protocol == "https" || protocol == "http" && result.protocol == "http")
    ) {
        store.message(R.string.invalid_video_segment_url)
    }
    return result
}

// Cache only the most recent identity key for this listening task, never on disk.
private class SegmentKey {
    private var cached: Pair<String, JSONArray>? = null

    suspend fun read(store: LibraryStore, url: URL): JSONArray = withContext(Dispatchers.IO) {
        val source = url.toString()
        cached?.takeIf { it.first == source }?.let { return@withContext it.second }
        val connection = url.openConnection() as HttpURLConnection
        try {
            connection.useCaches = false
            connection.connectTimeout = 15000
            connection.readTimeout = 20000
            checkCaptionResponse(connection.responseCode)
            checkForUser(connection.responseCode == 200) { store.message(R.string.core_invalid_segment_key) }
            val key = JSONArray()
            connection.inputStream.buffered().use { input ->
                repeat(16) {
                    val byte = input.read()
                    checkForUser(byte >= 0) { store.message(R.string.core_invalid_segment_key) }
                    key.put(byte)
                }
                checkForUser(input.read() == -1) { store.message(R.string.core_invalid_segment_key) }
            }
            cached = source to key
            key
        } finally {
            connection.disconnect()
        }
    }
}

private suspend fun sendBytes(store: LibraryStore, url: URL, session: String,
                              active: AtomicReference<HttpURLConnection?>, cached: File? = null) =
    withContext(Dispatchers.IO) {
        suspend fun push(input: java.io.InputStream) {
            val bytes = ByteArray(65536)
            while (true) {
                ensureActive()
                val n = input.read(bytes)
                if (n < 0) break
                while (true) {
                    when (AudioCore.push(session, bytes, n)) {
                        0 -> delay(25)
                        1 -> break
                        else -> throw UserFailure(store.message(R.string.audio_session_ended))
                    }
                }
            }
        }
        val local = try { cached?.inputStream() } catch (_: java.io.IOException) { null }
        if (local != null) {
            local.use { push(it) }
            return@withContext
        }
        val connection = url.openConnection() as HttpURLConnection
        active.set(connection)
        try {
            connection.connectTimeout = 15000
            connection.readTimeout = 20000
            connection.setRequestProperty("Accept-Encoding", "identity")
            checkCaptionResponse(connection.responseCode)
            checkForUser(connection.responseCode == 200) { store.message(R.string.unable_to_read_online_audio) }
            connection.inputStream.use {
                push(it)
            }
        } finally {
            active.compareAndSet(connection, null)
            connection.disconnect()
        }
    }

internal fun LibraryStore.listen(
    position: Long, bilingual: Boolean, missing: List<RowData>, local: Boolean,
    automatic: Boolean = false, foreignOnly: Boolean = automatic, inputLanguage: String = studio.s("watchLanguage").ifEmpty { language },
    style: String = preferredStyle, fresh: Boolean = false, split: Boolean = captionSplit(!fresh), cue: CueRequest? = null,
) {
    if (!canEditStudio) return
    beginCaptions(cue != null || bilingual || (!local && !automatic), true, generate = cue == null)
    val mediaId = id
    val item = selected ?: return
    val capture = webAudio?.takeIf { item.optBoolean("browserMedia") && webLive }
    val file = if (local) File(root,item.s("path")) else null
    val model = modelId("asr")
    val vad = modelId("vad")
    val resumeRun = if (!fresh && studio.optBoolean("watch")) studio.s("run") else ""
    val prior = if (resumeRun.isEmpty()) emptyList() else studio.list("recognizedWindows")
    val edition = if (fresh) UUID.randomUUID().toString() else studio.s("edition")
    val detectOverlap = split && playbackDuration > 0
    val useCloud = bilingual && cloud.enabled
    val localTranslation = bilingual && !useCloud
    val llm = if (localTranslation) modelId("translation") else ""
    val prompt = if (localTranslation) translationPrompt else ""
    val backend = translationBackend
    perform(message(R.string.preparing_subtitles), translating = localTranslation) {
        installMissingModels(missing)
        if (id != mediaId) return@perform
        val session = UUID.randomUUID().toString()
        val manifest = File(root, "incoming/$session.m3u8")
        while (!local && selected?.s("waitingForCache")?.isNotEmpty() == true) delay(60)
        var preview = selected?.s("preview").orEmpty()
        fun audioUrl(endpoint: String): URL = file?.toURI()?.toURL() ?: if (endpoint.isNotEmpty())
            URL(URL(address(endpoint) { message(R.string.enter_a_valid_url) }), "captions/" + endpoint.substringAfterLast('/'))
        else URL(address(item.s("url")) { message(R.string.enter_a_valid_url) })
        var base = audioUrl(preview)
        var after = -1L
        val segmentKey = SegmentKey()
        suspend fun playlist(): RowData {
            repeat(4) {
                transfer(base.toString(), manifest, limit = 8L * 1024 * 1024, responseUrl = { base = it })
                val plan =
                    request(
                        "playlist",
                        "online" to true,
                        "windows" to true,
                        "position" to position,
                        "after" to after,
                        "content" to withContext(Dispatchers.IO) { manifest.readText() },
                    )
                val next = plan.list("variants").firstOrNull() ?: return plan
                base = base.relative(this@listen, next.s("audio").ifEmpty { next.s("url") })
            }
            throw UserFailure(message(R.string.too_many_nested_playlists))
        }
        try {
            if (!local && !webLive && preview.isEmpty()) playbackTraffic.yieldToPlayer()
            val ext = base.path.substringAfterLast('.').lowercase()
            val sourceDuration = playbackDuration
            suspend fun onlinePlan(endpoint: String): RowData? {
                base = audioUrl(endpoint)
                return when (ext) {
                    "m3u8" -> playlist()
                    "mp4", "m4v", "mov", "webm", "mkv" -> rangePlan(base, sourceDuration)
                    else -> null
                }
            }
            suspend fun initialPlan(): RowData? {
                var attempt = 0
                while (true) {
                    currentCoroutineContext().ensureActive()
                    preview = selected?.s("preview").orEmpty()
                    try {
                        return onlinePlan(preview)
                    } catch (error: Exception) {
                        if (attempt >= 2 || (!retryableCaptionError(error) && preview == selected?.s("preview"))) throw error
                        delay(350L * ++attempt)
                    }
                }
            }
            val first = if (capture != null) null else if (file != null) {
                checkForUser(playbackDuration > 0) { message(R.string.wait_for_video) }
                val saved = if (resumeRun.isNotEmpty() && item.s("kind") == "downloaded")
                    request("resumePlan", "id" to mediaId, "run" to resumeRun, "duration" to playbackDuration)
                else null
                if (saved?.optBoolean("fromStream") == true) saved
                else if (item.s("reference").isNotEmpty())
                    request("rangePlan", "length" to item.getLong("size"), "duration" to playbackDuration,
                        "validator" to item.s("fingerprint"))
                else request("rangePlan", "length" to file.length(), "duration" to playbackDuration,
                    "validator" to file.lastModified())
            } else initialPlan()
            val length = first?.optLong("length") ?: 0L
            val format =
                if (capture != null) capture.start() else if (first == null || length > 0) ext else if (first.optBoolean("fragmented")) "mp4" else "ts"
            listening = true
            busy = if (local) message(R.string.transcribing) else message(R.string.transcribing_online_audio)
            progress = 0f
            val windows = first?.list("windows").orEmpty()
            val live = first?.optBoolean("live") ?: (capture != null || format == "flv")
            captions.sequential = live || windows.isEmpty()
            var windowEnds = JSONArray(windows.map { it.getLong("end") })
            val savedKey = if (!local && windowEnds.length() > 0 && resumeRun.isNotEmpty())
                request("resumePlan", "id" to mediaId, "run" to resumeRun, "preview" to preview.isNotEmpty(),
                    "windowEnds" to windowEnds, "rangeLength" to length).s("fingerprint")
            else ""
            val fingerprint = savedKey.ifEmpty { first?.s("fingerprint").orEmpty() }
            val cached = mutableSetOf<Long>()
            if (automatic && (live || (windows.isEmpty() && ext !in setOf("mp4", "mov", "m4v", "webm", "mkv"))))
                return@perform
            val context = translationContext
            val outputLanguage = target
            var regenerated: RowData? = null
            val pipeline = cue == null && windows.isNotEmpty() && supportsCaptionPipeline
            val connection = AtomicReference<HttpURLConnection?>(null)
            var interrupted = false
            var deferred = false
            var activeWindows = emptyMap<Long, RowData>()
            var validator = first?.s("validator").orEmpty()
            suspend fun reconnect() {
                val current = selected?.s("preview").orEmpty()
                if (local || current == preview) return
                // Loopback URLs die with the transfer. Preserve the run only for matching media boundaries.
                val plan = onlinePlan(current)
                checkForUser(plan != null && plan.optLong("length") == length &&
                    plan.optBoolean("fragmented") == first?.optBoolean("fragmented") &&
                    plan.list("windows").map { it.getLong("end") } == windows.map { it.getLong("end") }) {
                    message(R.string.video_changed)
                }
                activeWindows = plan!!.list("windows").associateBy { it.getLong("anchor") }
                validator = plan.s("validator")
                preview = current
            }
            suspend fun process(initial: RowData?, session: String, nextWindowEnd: Long = 0L, deferPast: Boolean = false) {
                val priority = if (localTranslation) prepareTranslation(mediaId, session).second else captionPosition
                coroutineScope {
                    val reader = async {
                        val result = request(
                            if (local) "watch" else "listen",
                            "id" to mediaId,
                            "session" to session, "position" to priority, "deferPast" to deferPast,
                            "format" to format,
                            "anchor" to
                                (initial?.optLong("anchor") ?: if (live) position else 0L),
                            "model" to model,
                            "vad" to vad,
                            "overlapOnly" to (windows.isNotEmpty() && detectOverlap),
                            "pipeline" to pipeline, "edition" to edition,
                            "nextWindowEnd" to nextWindowEnd,
                            "llm" to llm,
                            "style" to style,
                            "foreignOnly" to foreignOnly,
                            "explicit" to (!automatic && localTranslation),
                            "vodKey" to fingerprint,
                            "preview" to preview.isNotEmpty(),
                            "windowCount" to windows.size,
                            "windowEnd" to (initial?.optLong("end") ?: 0L),
                            "windowEnds" to windowEnds,
                            "fromStream" to (first?.optBoolean("fromStream") == true),
                            "rangeLength" to length,
                            "contextLines" to if (localTranslation) context else 0,
                            "translationBackend" to if (localTranslation) backend else "cpu",
                            "translationPrompt" to prompt,
                            "language" to inputLanguage,
                            "target" to outputLanguage,
                            *(if (cue != null) arrayOf("regenerate" to cue.selection) else emptyArray()),
                        )
                        deferred = result.optBoolean("deferred")
                        windowEnds = JSONArray()
                        if (cue != null) regenerated = result
                        result.list("completed").forEach { cached.add(it.getLong("anchor")) }
                    }
                    try {
                        if (local) {
                            reader.await()
                            return@coroutineScope
                        }
                        while (request("status").s("stream") != session) {
                            if (reader.isCompleted) {
                                reader.await()
                                return@coroutineScope
                            }
                            delay(60)
                        }
                        if (interrupted) throw CancellationException()
                        if (length > 0) {
                            feedRanges(base, session, length, validator, connection, preview.isNotEmpty())
                            reader.await()
                            return@coroutineScope
                        } else if (capture != null) capture.audio(session)
                        else if (initial == null) sendBytes(this@listen, base, session, connection)
                        else {
                            var plan: RowData = initial
                            while (isActive) {
                                for (part in plan.list("parts")) {
                                    val address = base.relative(this@listen, part.s("url"))
                                    val filePart = saving?.takeIf { !live && it.source == item.s("url") }
                                        ?.cachedParts?.get(address.toString())
                                    if (!live && filePart == null && preview.isEmpty()) playbackTraffic.yieldToPlayer()
                                    val encrypted = part.s("key").isNotEmpty()
                                    if (encrypted) {
                                        val key = segmentKey.read(this@listen, base.relative(this@listen, part.s("key")))
                                        request("streamCipher", "session" to session, "key" to key, "iv" to part.s("iv"))
                                    }
                                    sendBytes(this@listen, address, session, connection, filePart)
                                    if (encrypted) request("streamCipher", "session" to session, "finish" to true)
                                    if (part.has("sequence")) after = part.getLong("sequence")
                                }
                                if (!plan.optBoolean("live")) break
                                delay(1500)
                                plan = playlist()
                            }
                        }
                        AudioCore.push(session, byteArrayOf(), 0)
                        reader.await()
                    } finally {
                        if (!reader.isCompleted) withContext(NonCancellable) {
                            request("interruptWindow", "session" to session)
                        }
                    }
                }
            }
            suspend fun generate(publish: () -> Unit) {
                if (windows.isEmpty()) {
                    process(first, session)
                    publish()
                    return
                }
                val pending = windows.toMutableList()
                // A recognized window may still have untranslated lines. Keep it in the
                // work list until the core confirms both stages for the selected version.
                val anchors = prior.associate { it.getLong("anchor") to it.getLong("end") }
                val finished = windows.filter {
                    anchors[it.getLong("anchor")] == it.getLong("end")
                }.associateBy { it.getLong("anchor") }.toMutableMap()
                val duration = windows.maxOf { it.getLong("end") }
                captions.before = if (prior.isEmpty()) studio.s("run") else ""
                captions.coverage = WindowCoverage.from(finished.values, duration, pending)
                val backfill = mutableListOf<RowData>()
                while (pending.isNotEmpty() || backfill.isNotEmpty()) {
                    currentCoroutineContext().ensureActive()
                    if (!local && preview.isEmpty()) playbackTraffic.yieldToPlayer()
                    if (pending.isEmpty() || interrupted && backfill.isNotEmpty()) {
                        pending.addAll(backfill)
                        pending.sortBy { it.getLong("anchor") }
                        backfill.clear()
                    }
                    val next = nextCaptionWindow(pending, captionPosition)
                    val window = pending[next]
                    var token = UUID.randomUUID().toString()
                    interrupted = false
                    onWindowSeek = { ms ->
                        if (ms !in window.getLong("anchor") until window.getLong("end")) {
                            interrupted = true
                            connection.getAndSet(null)?.let { current ->
                                this@listen.launch { withContext(Dispatchers.IO) { current.disconnect() } }
                            }
                            val active = token
                            this@listen.launch { request("interruptWindow", "session" to active) }
                        }
                    }
                    val following = pending.getOrNull(next + 1)?.takeIf {
                        pipeline && local && localTranslation && it.getLong("anchor") == window.getLong("end")
                    }
                    if (following != null) onWindowReady = { end ->
                        if (end == window.getLong("end")) {
                            captions.coverage = WindowCoverage.from(finished.values + window, duration, pending - window)
                            onWindowReady = null
                        }
                    }
                    try {
                        for (attempt in 0..2) {
                            try {
                                reconnect()
                                if (interrupted) throw CancellationException()
                                process(activeWindows[window.getLong("anchor")] ?: window, token, following?.getLong("end") ?: 0L,
                                    deferPast = next < pending.lastIndex && window.getLong("end") > captionPosition)
                                break
                            } catch (error: Exception) {
                                currentCoroutineContext().ensureActive()
                                if (local || interrupted || attempt >= 2 ||
                                    (!retryableCaptionError(error) && preview == selected?.s("preview"))) throw error
                                delay(350L * (attempt + 1))
                                if (interrupted) throw error
                                token = UUID.randomUUID().toString()
                            }
                        }
                        if (deferred) backfill.add(window)
                        finished[window.getLong("anchor")] = pending.removeAt(next)
                        if (cached.isNotEmpty()) {
                            pending.removeAll {
                                if (it.getLong("anchor") in cached) { finished[it.getLong("anchor")] = it; true } else false
                            }
                            cached.clear()
                        }
                        captions.coverage = WindowCoverage.from(finished.values, duration, pending)
                        if (useCloud) publish() else refreshSubtitles(mediaId, confirmed = true)
                    } catch (e: Exception) {
                        currentCoroutineContext().ensureActive()
                        if (!interrupted) throw e
                        // Publish committed rows even if the rest of this window is still pending.
                        refreshSubtitles(mediaId)
                    } finally {
                        onWindowSeek = null
                        onWindowReady = null
                    }
                }
            }
            if (cue == null) {
                followCloud(useCloud, mediaId, style, automatic, ::generate)
                // Silence is an answer too. Without a word about it the page would look as if nothing had been done.
                if (refreshSubtitles(mediaId, confirmed = true)?.heardNothing == true) note = message(R.string.core_no_speech_detected)
            }
            else {
                val window = cue.window(windows)
                if (live || window == null) throw UserFailure(message(R.string.regenerate_unavailable))
                captions.sequential = true
                process(window, session)
                if (useCloud) regenerated?.let { translateRegenerated(mediaId, style, it) }
            }
        } finally {
            capture?.end()
            listening = false
            manifest.delete()
            File(manifest.path + ".resume").delete()
        }
    }
}
