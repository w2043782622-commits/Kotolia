package com.siulyn.kotolia.downloads

import com.siulyn.kotolia.R
import com.siulyn.kotolia.core.checkForUser
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.diagnostics.Diagnostics
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import kotlinx.coroutines.*

internal fun fingerprint(text: String) =
    java.security.MessageDigest.getInstance("SHA-256").digest(text.toByteArray()).joinToString("") {
        "%02x".format(it)
    }

internal suspend fun LibraryStore.transfer(
    url: String,
    file: File,
    expected: Long = 0,
    limit: Long = Long.MAX_VALUE,
    video: PlaybackDownload? = null,
    packOffset: Long? = null,
    playback: Boolean = false,
    responseUrl: ((URL) -> Unit)? = null,
) =
    withContext(Dispatchers.IO) {
        // An on-demand segment is already requested by playback or recognition.
        // Repeated four-second delays per MiB can exhaust the caption reader timeout.
        val background = video != null && !playback && !video.startingPlayback(this@transfer)
        if (background) playbackTraffic.yieldToPlayer(download = true)
        suspend fun perform() {
            transferFile(url, file, expected, limit, video, packOffset, responseUrl, background)
        }
        if (video == null) perform() else video.budget.run(playback = !background) { perform() }
    }

private suspend fun LibraryStore.transferFile(
    url: String, file: File, expected: Long, limit: Long, video: PlaybackDownload?,
    packOffset: Long?, responseUrl: ((URL) -> Unit)?, background: Boolean,
) {
    val meta = File(file.path + ".resume")
    val identity = fingerprint(url)
    val flags = if (meta.isFile) meta.readLines() else emptyList()
    val start =
        if (flags.size == 2 && flags.first() == identity && flags.last().isNotBlank())
            file.length()
        else 0L
    val link = URL(url)
    check(link.protocol in listOf("https", "http") && link.userInfo == null)
    val connection = link.openConnection() as HttpURLConnection
    connection.connectTimeout = 15000
    connection.readTimeout = 30000
    connection.setRequestProperty("Accept-Encoding", "identity")
    if (start > 0) {
        connection.setRequestProperty("Range", "bytes=$start-")
        connection.setRequestProperty("If-Range", flags.last())
    }
    try {
        val code = connection.responseCode
        if (video != null) connection.checkThrottle()
        responseUrl?.invoke(connection.url)
        val validator =
            connection.getHeaderField("ETag")?.takeUnless { it.startsWith("W/") }
                ?: connection.getHeaderField("Last-Modified").orEmpty()
        val append =
            code == 206 &&
                start > 0 &&
                validator == flags.last() &&
                connection.getHeaderField("Content-Range")?.startsWith("bytes $start-") ==
                    true
        if (code == 416 || code == 206 && !append) meta.delete()
        if (code != 200 && !append) Diagnostics.event("transfer.failed", code)
        checkForUser(code == 200 || append) { localizedContext.getString(R.string.download_failed_code, code) }
        val total =
            if (expected > 0) expected
            else connection.contentLengthLong + if (append) start else 0
        connection.inputStream.use { input ->
            java.io.FileOutputStream(file, append).use { out ->
                meta.writeText(identity + "\n" + validator)
                val bytes = ByteArray(65536)
                var count = if (append) start else 0
                var nextCheck = count + 1048576L
                var lastReport = 0L
                while (true) {
                    currentCoroutineContext().ensureActive()
                    if (background && count >= nextCheck) {
                        playbackTraffic.yieldToPlayer(download = true)
                        nextCheck = count + 1048576L
                    }
                    val n = input.read(bytes)
                    if (n < 0) break
                    count += n
                    checkForUser(count <= limit && (expected == 0L || count <= expected)) {
                        message(R.string.file_size_mismatch)
                    }
                    out.write(bytes, 0, n)
                    if (packOffset != null) {
                        val now = android.os.SystemClock.elapsedRealtime()
                        if (now - lastReport >= 100 || count == total) {
                            lastReport = now
                            packDownload = packDownload?.copy(bytes = packOffset + count)
                            progress = packDownload?.fraction?.toFloat() ?: 0f
                        }
                    } else if (video == null) {
                        if (total > 0) progress = count.toFloat() / total
                    } else {
                        video.received.addAndGet(n.toLong())
                        if (file.name == video.key) {
                            video.bytes = count
                            video.total = total.coerceAtLeast(0)
                        }
                    }
                }
                checkForUser(count > 0 && (total <= 0 || count == total)) { message(R.string.resume_incomplete_file) }
            }
        }
        meta.delete()
    } finally {
        connection.disconnect()
    }
}
