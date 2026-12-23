package com.siulyn.kotolia.downloads

import java.net.HttpURLConnection
import java.util.concurrent.atomic.AtomicLong
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.delay
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit

internal class DownloadThrottle(val seconds: Long = 0) : Exception()

internal fun HttpURLConnection.checkThrottle() {
    if (responseCode == 429 || responseCode == 503)
        throw DownloadThrottle(getHeaderField("Retry-After")?.toLongOrNull() ?: 0)
}

/** Resize in place: an existing transfer keeps its permit until its request finishes. */
internal class DownloadSlots(private var limit: Int) {
    private val waiting = ArrayDeque<CompletableDeferred<Unit>>()
    private var active = 0

    @Synchronized fun resize(count: Int) {
        limit = count
        admit()
    }

    private fun admit() {
        while (active < limit && waiting.isNotEmpty()) {
            active++
            waiting.removeFirst().complete(Unit)
        }
    }

    suspend fun <T> run(body: suspend () -> T): T {
        val ticket = CompletableDeferred<Unit>()
        synchronized(this) {
            waiting.addLast(ticket)
            admit()
        }
        try {
            ticket.await()
            currentCoroutineContext().ensureActive()
            return body()
        } finally {
            synchronized(this) {
                // A cancellation can race with the grant, before await resumes.
                if (!waiting.remove(ticket)) active--
                admit()
            }
        }
    }
}

internal class VideoRequests {
    companion object {
        const val DEFAULT = 32
        const val RESERVED = 4
        val choices = listOf(8, 16, 24, 32, 48, 64)
        fun valid(value: Int) = if (value in choices) value else DEFAULT
        val shared = VideoRequests()
    }

    val playback = DownloadSlots(RESERVED)
    val downloads = DownloadSlots(DEFAULT - RESERVED)
    fun resize(total: Int) = downloads.resize(valid(total) - RESERVED)
}

internal class DownloadBudget(private val pool: VideoRequests = VideoRequests.shared) {

    private class RetrySerially : Exception()
    private val recovery = Semaphore(1)
    private val retryAt = AtomicLong(Long.MIN_VALUE)
    private val now get() = System.nanoTime() / 1_000_000L
    val limited get() = now < retryAt.get() + 30_000L

    suspend fun <T> run(playback: Boolean = false, body: suspend () -> T): T {
        val requests = if (playback) pool.playback else pool.downloads
        var attempt = 0
        while (true) {
            try {
                // Throttling can start while this request waits for a global permit.
                if (!limited) return requests.run {
                    if (limited) throw RetrySerially()
                    body()
                }
                return recovery.withPermit {
                    delay(retryAt.get() - now)
                    requests.run(body)
                }
            } catch (_: RetrySerially) {
                continue
            } catch (throttle: DownloadThrottle) {
                val until = now + maxOf(1L shl attempt, throttle.seconds.coerceAtMost(60)) * 1000L
                retryAt.updateAndGet { maxOf(it, until) }
                if (attempt == 2 || throttle.seconds > 60) throw throttle
                attempt++
            }
        }
    }
}
