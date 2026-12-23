package com.siulyn.kotolia.downloads

import com.siulyn.kotolia.R
import com.siulyn.kotolia.core.checkForUser
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import kotlinx.coroutines.*

/** Probe range support once. A server without byte ranges can only supply a background save. */
internal suspend fun PlaybackDownload.direct(runtime: DownloadRuntime, file: File, ext: String) = withContext(Dispatchers.IO) {
    fun open(from: Long, end: Long) = (URL(source).openConnection() as HttpURLConnection).apply {
        connectTimeout = 15000
        readTimeout = 20000
        setRequestProperty("Range", "bytes=$from-$end")
        setRequestProperty("Accept-Encoding", "identity")
    }
    suspend fun plain() {
        if (streaming) throw CancellationException()
        switchToPlain(runtime)
        File(file.path + ".ranges").delete()
        runtime.transferFile(this@direct, file)
    }
    if (File(file.path + ".resume").exists()) return@withContext plain()
    val probe = budget.run(playback = startingPlayback(runtime)) {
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
    begin(runtime, "length" to length, "ext" to ext, "source" to source, "validator" to rangeValidator)
    fetchRanges(runtime, file, length, parallel = true) { start, count, chunk ->
        val end = start + count - 1
        val request = open(start, end)
        try {
            if (validator != null) request.setRequestProperty("If-Range", validator)
            request.checkThrottle()
            checkForUser(request.responseCode == 206 &&
                request.getHeaderField("Content-Range") == "bytes $start-$end/$length") {
                runtime.message(R.string.video_changed)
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
                        checkForUser(remaining >= 0) { runtime.message(R.string.file_size_mismatch) }
                        output.write(buffer, 0, n)
                        received.addAndGet(n.toLong())
                    }
                    checkForUser(remaining == 0) { runtime.message(R.string.resume_incomplete_file) }
                }
            }
        } finally {
            request.disconnect()
        }
    }
}
