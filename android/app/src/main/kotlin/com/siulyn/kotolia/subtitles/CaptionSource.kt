package com.siulyn.kotolia.subtitles

import com.siulyn.kotolia.AudioCore
import com.siulyn.kotolia.R
import com.siulyn.kotolia.browser.WebCapture
import com.siulyn.kotolia.core.*
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.UUID
import java.util.concurrent.atomic.AtomicReference
import kotlinx.coroutines.*
import org.json.JSONArray

private fun URL.relative(access: CaptionInput, link: String): URL {
    val result = URL(this, link)
    checkForUser(
        result.userInfo == null &&
            (result.protocol == "https" || protocol == "http" && result.protocol == "http")
    ) {
        access.message(R.string.invalid_video_segment_url)
    }
    return result
}

// Cache only the most recent identity key for this listening task, never on disk.
private class SegmentKey {
    private var cached: Pair<String, JSONArray>? = null

    suspend fun read(access: CaptionInput, url: URL, active: AtomicReference<HttpURLConnection?>): JSONArray = withContext(Dispatchers.IO) {
        val source = url.toString()
        cached?.takeIf { it.first == source }?.let { return@withContext it.second }
        val connection = url.openConnection() as HttpURLConnection
        active.set(connection)
        try {
            connection.useCaches = false
            connection.connectTimeout = 15000
            connection.readTimeout = 20000
            checkCaptionResponse(connection.responseCode)
            checkForUser(connection.responseCode == 200) { access.message(R.string.core_invalid_segment_key) }
            val key = JSONArray()
            connection.inputStream.buffered().use { input ->
                repeat(16) {
                    val byte = input.read()
                    checkForUser(byte >= 0) { access.message(R.string.core_invalid_segment_key) }
                    key.put(byte)
                }
                checkForUser(input.read() == -1) { access.message(R.string.core_invalid_segment_key) }
            }
            cached = source to key
            key
        } finally {
            active.compareAndSet(connection, null)
            connection.disconnect()
        }
    }
}

private suspend fun sendBytes(access: CaptionInput, url: URL, session: String,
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
                        else -> throw UserFailure(access.message(R.string.audio_session_ended))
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
            checkForUser(connection.responseCode == 200) { access.message(R.string.unable_to_read_online_audio) }
            connection.inputStream.use {
                push(it)
            }
        } finally {
            active.compareAndSet(connection, null)
            connection.disconnect()
        }
    }

/** Audio input and transport state for a single listen operation. */
internal class CaptionSource(
    private val access: CaptionInput, private val media: MediaRecord, private val local: Boolean,
    val position: Long, private val capture: WebCapture?,
) {
    val session = UUID.randomUUID().toString()
    private val manifest = File(access.root, "incoming/$session.m3u8")
    private val file = if (local) File(access.root, media.path) else null
    private val segmentKey = SegmentKey()
    private lateinit var base: URL
    private var duration = 0L
    private var ext = ""
    private var preview = ""
    private var activeWindows = emptyMap<Long, RowData>()
    var first: RowData? = null
        private set
    lateinit var plan: CaptionPlan
        private set
    lateinit var format: String
        private set
    var live = false
        private set
    var fingerprint = ""
        private set
    val previewing get() = preview.isNotEmpty()
    val changed get() = preview != access.preview
    val supportsAutomatic get() = !live && (plan.windows.isNotEmpty() || ext in rangeFormats)

    private fun audioUrl(endpoint: String): URL = file?.toURI()?.toURL() ?: if (endpoint.isNotEmpty())
        URL(access.audioURL(endpoint), "captions/" + endpoint.substringAfterLast('/'))
    else access.audioURL(media.url)

    private suspend fun playlist(after: Long = -1L): RowData {
        repeat(4) {
            base = access.manifest(base, manifest)
            val plan = access.request(AudioCommand.Playlist, "online" to true, "windows" to true,
                "position" to position, "after" to after, "content" to withContext(Dispatchers.IO) { manifest.readText() })
            val next = plan.list("variants").firstOrNull() ?: return plan
            base = base.relative(access, next.s("audio").ifEmpty { next.s("url") })
        }
        throw UserFailure(access.message(R.string.too_many_nested_playlists))
    }

    private suspend fun onlinePlan(endpoint: String): RowData? {
        base = audioUrl(endpoint)
        return when (ext) {
            "m3u8" -> playlist()
            in rangeFormats -> access.rangePlan(base, duration)
            else -> null
        }
    }

    private suspend fun localPlan(file: File, resumeRun: String): RowData {
        checkForUser(duration > 0) { access.message(R.string.wait_for_video) }
        if (resumeRun.isNotEmpty() && media.downloaded) {
            val saved = access.request(AudioCommand.Resume, "id" to media.id, "run" to resumeRun, "duration" to duration)
            if (saved.optBoolean("fromStream")) return saved
        }
        if (media.linked) return access.request(AudioCommand.Ranges, "length" to media.linkedSize,
            "duration" to duration, "validator" to media.fingerprint)
        return withContext(Dispatchers.IO) {
            access.request(AudioCommand.Ranges, "length" to file.length(), "duration" to duration, "validator" to file.lastModified())
        }
    }

    suspend fun prepare(resumeRun: String) {
        while (!local && access.waitingForCache) delay(60)
        preview = access.preview.orEmpty()
        base = audioUrl(preview)
        if (!local && !access.webLive && !previewing) access.yieldToPlayer()
        duration = access.playbackDuration
        ext = base.path.substringAfterLast('.').lowercase()
        val initial = when {
            capture != null -> null
            file != null -> localPlan(file, resumeRun)
            else -> retryCaption(changed = { changed }) {
                preview = access.preview.orEmpty()
                onlinePlan(preview)
            }
        }
        first = initial
        plan = CaptionPlan.decode(initial) ?: throw UserFailure(access.message(R.string.video_changed))
        format = when {
            capture != null -> capture.start()
            initial == null || plan.length > 0 -> ext
            initial.optBoolean("fragmented") -> "mp4"
            else -> "ts"
        }
        live = initial?.optBoolean("live") ?: (capture != null || format == "flv")
        val saved = if (!local && plan.windows.isNotEmpty() && resumeRun.isNotEmpty())
            access.request(AudioCommand.Resume, "id" to media.id, "run" to resumeRun, "preview" to previewing,
                "windowEnds" to JSONArray(plan.ends), "rangeLength" to plan.length).s("fingerprint")
        else ""
        fingerprint = saved.ifEmpty { initial?.s("fingerprint").orEmpty() }
    }

    suspend fun yieldToPlayer() {
        if (!local && !previewing) access.yieldToPlayer()
    }

    suspend fun reconnect() {
        val current = access.preview.orEmpty()
        if (local || current == preview) return
        val next = onlinePlan(current)
        val replacement = CaptionPlan.decode(next)
        if (next == null || replacement == null || !plan.matches(replacement))
            throw UserFailure(access.message(R.string.video_changed))
        activeWindows = replacement.windows.associate { it.start to it.row }
        first = next
        preview = current
    }

    suspend fun feed(initial: RowData?, token: String, connection: AtomicReference<HttpURLConnection?>) {
        if (plan.length > 0) {
            access.feedRanges(base, token, plan.length, first?.s("validator").orEmpty(), connection, previewing)
            return
        }
        when {
            capture != null -> capture.audio(token)
            initial == null -> sendBytes(access, base, token, connection)
            else -> feedPlaylist(activeWindows[initial.optLong("anchor")] ?: initial, token, connection)
        }
        AudioCore.push(token, byteArrayOf(), 0)
    }

    private suspend fun feedPlaylist(initial: RowData, token: String, connection: AtomicReference<HttpURLConnection?>) {
        var playlist = initial
        var after = -1L
        while (true) {
            currentCoroutineContext().ensureActive()
            for (part in playlist.list("parts")) {
                val address = base.relative(access, part.s("url"))
                val cached = if (live) null else access.cachedPart(media.url, address)
                if (!live && cached == null) yieldToPlayer()
                val encrypted = part.s("key").isNotEmpty()
                if (encrypted) {
                    val key = segmentKey.read(access, base.relative(access, part.s("key")), connection)
                    access.request(AudioCommand.Cipher, "session" to token, "key" to key, "iv" to part.s("iv"))
                }
                sendBytes(access, address, token, connection, cached)
                if (encrypted) access.request(AudioCommand.Cipher, "session" to token, "finish" to true)
                if (part.has("sequence")) after = part.getLong("sequence")
            }
            if (!playlist.optBoolean("live")) break
            delay(1500)
            playlist = this.playlist(after)
        }
    }

    suspend fun close() {
        capture?.end()
        withContext(NonCancellable + Dispatchers.IO) {
            manifest.delete()
            File(manifest.path + ".resume").delete()
        }
    }

    private companion object {
        val rangeFormats = setOf("mp4", "mov", "m4v", "webm", "mkv")
    }
}
