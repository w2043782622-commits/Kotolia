package com.siulyn.kotolia.subtitles

import com.siulyn.kotolia.AudioCore
import com.siulyn.kotolia.R
import com.siulyn.kotolia.core.checkForUser
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import java.io.IOException
import java.io.File
import java.io.RandomAccessFile
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.atomic.AtomicReference
import kotlinx.coroutines.*

private fun URL.openRange(start: Long, count: Int) = (openConnection() as HttpURLConnection).apply {
    connectTimeout = 15000
    readTimeout = 20000
    setRequestProperty("Accept-Encoding", "identity")
    setRequestProperty("Range", "bytes=$start-${start + count - 1}")
}

internal suspend fun LibraryStore.rangePlan(url: URL, duration: Long): RowData? {
    if (duration !in 1..86400000L) return null
    return withContext(Dispatchers.IO) {
        val connection = url.openRange(0, 1)
        try {
            checkCaptionResponse(connection.responseCode)
            if (connection.responseCode != 206) return@withContext null
            val range = connection.getHeaderField("Content-Range") ?: return@withContext null
            val length = range.removePrefix("bytes 0-0/").toLongOrNull() ?: return@withContext null
            if (length < 1) return@withContext null
            val validator = connection.getHeaderField("ETag") ?: connection.getHeaderField("Last-Modified").orEmpty()
            request("rangePlan", "length" to length, "duration" to duration, "validator" to validator).put("validator", validator)
        } finally {
            connection.disconnect()
        }
    }
}

private suspend fun LibraryStore.cachedRange(
    url: URL, validator: String, length: Long, start: Long, count: Int,
): ByteArray? {
    val download = saving ?: return null
    if (download.source != url.toString() || download.endpoint.isEmpty() || download.finalizing ||
        download.total != length || download.rangeValidator != validator) return null
    val state = request("previewRange", "token" to download.token, "length" to length, "start" to start, "count" to count)
    if (!state.optBoolean("ready") || saving !== download || download.finalizing) return null
    return try {
        RandomAccessFile(File(root, "incoming/" + download.key), "r").use { file ->
            file.seek(start)
            ByteArray(count).also { file.readFully(it) }
        }
    } catch (_: IOException) { null }
}

internal suspend fun LibraryStore.feedRanges(
    url: URL, session: String, length: Long, validator: String,
    active: AtomicReference<HttpURLConnection?>, preview: Boolean,
) =
    withContext(Dispatchers.IO) {
        while (isActive) {
            val range = request("streamRange", "session" to session)
            if (range.optBoolean("done")) break
            val start = range.getLong("start")
            if (start < 0) continue
            val count = range.getInt("count")
            val cached = cachedRange(url, validator, length, start, count)
            if (cached != null) {
                ensureActive()
                checkForUser(AudioCore.push(session, cached, count) == 1) { message(R.string.audio_session_ended) }
                continue
            }
            if (!preview) playbackTraffic.yieldToPlayer()
            val connection = url.openRange(start, count)
            active.set(connection)
            try {
                checkCaptionResponse(connection.responseCode)
                checkForUser(connection.responseCode == 206 &&
                    connection.getHeaderField("Content-Range") == "bytes $start-${start + count - 1}/$length"
                ) { message(R.string.seek_unsupported) }
                val bytes = ByteArray(count)
                java.io.DataInputStream(connection.inputStream).use { it.readFully(bytes) }
                ensureActive()
                checkForUser(AudioCore.push(session, bytes, count) == 1) { message(R.string.audio_session_ended) }
            } finally {
                active.compareAndSet(connection, null)
                connection.disconnect()
            }
        }
    }
