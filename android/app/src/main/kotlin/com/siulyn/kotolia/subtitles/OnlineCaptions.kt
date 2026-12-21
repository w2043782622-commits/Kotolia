package com.siulyn.kotolia.subtitles

import androidx.compose.runtime.*
import com.siulyn.kotolia.AudioCore
import com.siulyn.kotolia.R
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
import com.siulyn.kotolia.models.splitOverlap
import java.io.File
import org.json.JSONArray
import java.net.HttpURLConnection
import java.net.URL
import java.util.UUID
import kotlinx.coroutines.*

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

private suspend fun sendBytes(store: LibraryStore, url: URL, session: String, cached: File? = null) =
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
        try {
            connection.connectTimeout = 15000
            connection.readTimeout = 20000
            connection.setRequestProperty("Accept-Encoding", "identity")
            checkForUser(connection.responseCode == 200) { store.message(R.string.unable_to_read_online_audio) }
            connection.inputStream.use {
                push(it)
            }
        } finally {
            connection.disconnect()
        }
    }

internal fun LibraryStore.listen(
    position: Long, bilingual: Boolean, missing: List<RowData>, local: Boolean,
    automatic: Boolean = false, foreignOnly: Boolean = automatic, inputLanguage: String = studio.s("watchLanguage").ifEmpty { language },
    style: String = preferredStyle, split: Boolean = splitOverlap, cue: CueRequest? = null, fresh: Boolean = false,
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
        val preview = item.s("preview")
        var base = file?.toURI()?.toURL() ?: if (preview.isNotEmpty())
            URL(URL(address(preview) { message(R.string.enter_a_valid_url) }), "captions/" + preview.substringAfterLast('/'))
        else URL(address(item.s("url")) { message(R.string.enter_a_valid_url) })
        var after = -1L
        val segmentKey = SegmentKey()
        suspend fun playlist(): RowData {
            repeat(4) {
                transfer(base.toString(), manifest, limit = 8L * 1024 * 1024)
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
            if (!local && !webLive) playbackTraffic.yieldToPlayer()
            val ext = base.path.substringAfterLast('.').lowercase()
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
            } else when (ext) {
                "m3u8" -> playlist()
                "mp4", "m4v", "mov", "webm", "mkv" -> rangePlan(base)
                else -> null
            }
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
            suspend fun process(initial: RowData?, session: String, nextWindowEnd: Long = 0L) {
                coroutineScope {
                    val reader = async {
                        val result = request(
                            if (local) "watch" else "listen",
                            "id" to mediaId,
                            "session" to session,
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
                        if (length > 0) {
                            feedRanges(base, session, length, first?.s("validator").orEmpty())
                            reader.await()
                            return@coroutineScope
                        } else if (capture != null) capture.audio(session)
                        else if (initial == null) sendBytes(this@listen, base, session)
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
                                    sendBytes(this@listen, address, session, filePart)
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
                val finished = mutableListOf<RowData>()
                val duration = windows.maxOf { it.getLong("end") }
                captions.coverage = WindowCoverage(0, duration, 0)
                while (pending.isNotEmpty()) {
                    currentCoroutineContext().ensureActive()
                    if (!local) playbackTraffic.yieldToPlayer()
                    val next = pending.indexOfFirst { it.optLong("end") > playbackMs }.coerceAtLeast(0)
                    val window = pending[next]
                    val token = UUID.randomUUID().toString()
                    var interrupted = false
                    onWindowSeek = { ms ->
                        if (ms !in window.getLong("anchor") until window.getLong("end")) {
                            interrupted = true
                            this@listen.launch { request("interruptWindow", "session" to token) }
                        }
                    }
                    val following = pending.getOrNull(next + 1)?.takeIf {
                        pipeline && local && localTranslation && it.getLong("anchor") == window.getLong("end")
                    }
                    if (following != null) onWindowReady = { end ->
                        if (end == window.getLong("end")) {
                            captions.coverage = WindowCoverage.from(finished + window, duration, end)
                            onWindowReady = null
                        }
                    }
                    try {
                        process(window, token, following?.getLong("end") ?: 0L)
                        finished += pending.removeAt(next)
                        if (cached.isNotEmpty()) {
                            pending.removeAll {
                                if (it.getLong("anchor") in cached) { finished += it; true } else false
                            }
                            cached.clear()
                        }
                        captions.coverage = WindowCoverage.from(finished, duration, window.getLong("end"))
                        publish()
                    } catch (e: Exception) {
                        currentCoroutineContext().ensureActive()
                        if (!interrupted) throw e
                    } finally {
                        onWindowSeek = null
                        onWindowReady = null
                    }
                }
            }
            if (cue == null) followCloud(useCloud, mediaId, style, automatic, ::generate)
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
