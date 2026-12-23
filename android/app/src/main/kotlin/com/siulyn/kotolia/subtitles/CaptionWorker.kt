package com.siulyn.kotolia.subtitles

import com.siulyn.kotolia.core.CaptionRequest
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.WindowResult
import kotlinx.coroutines.*
import org.json.JSONArray

/** A worker can publish only its current attempt and progress, never replace the selection. */
internal interface CaptionRuntime {
    val captionPosition: Long
    val connection: java.util.concurrent.atomic.AtomicReference<java.net.HttpURLConnection?>
    fun translationPosition(media: String, token: String): Long
    fun setAttempt(attempt: WindowAttempt?)
    fun setCoverage(coverage: WindowCoverage)
    suspend fun readWindow(config: CaptionRequest, args: Array<Pair<String, Any>>): WindowResult
    suspend fun activeStream(): String
    suspend fun interruptWindow(token: String)
    suspend fun refreshAfterSeek(media: String)
}

/** Reader and producer live in one scope. A cache hit can finish before a stream ever opens. */
internal class CaptionWorker(
    private val runtime: CaptionRuntime,
    private val source: CaptionSource,
    private val config: CaptionRequest,
) {
    private var windowEnds = JSONArray(source.plan.ends)
    private val prefetch = config.pipeline && config.local && config.localTranslation

    suspend fun process(
        input: RowData?, attempt: WindowAttempt? = null, nextEnd: Long = 0L, deferPast: Boolean = false,
    ): WindowResult = coroutineScope {
        val token = attempt?.token ?: source.session
        val priority = if (config.localTranslation) runtime.translationPosition(config.mediaId, token)
            else runtime.captionPosition
        val args = config.arguments(token, priority,
            input?.optLong("anchor") ?: if (source.live) source.position else 0L,
            input?.optLong("end") ?: 0L, nextEnd, deferPast, source.previewing, windowEnds)
        val reader = async {
            val result = runtime.readWindow(config, args)
            // The core persisted the plan. Retries before this point still need all boundaries.
            windowEnds = JSONArray()
            result
        }
        try {
            if (config.local) return@coroutineScope reader.await()
            val open = awaitCaptionStream(token,
                finished = { reader.isCompleted }, interrupted = { attempt?.interrupted == true },
                status = { runtime.activeStream() })
            if (open) source.feed(input, token, runtime.connection)
            reader.await()
        } finally {
            if (!reader.isCompleted) withContext(NonCancellable) {
                runtime.interruptWindow(token)
            }
        }
    }

    suspend fun generate(recognized: Set<Long>, publish: suspend () -> Unit) {
        val plan = source.plan
        val heard = recognized.toMutableSet()
        runtime.setCoverage(plan.coverage(heard))
        var interrupted = false
        CaptionScheduler(plan.windows).use { queue ->
            while (true) {
                currentCoroutineContext().ensureActive()
                source.yieldToPlayer()
                val choice = queue.next(runtime.captionPosition, interrupted) ?: break
                interrupted = false
                val next = if (prefetch) choice.nextEnd else 0L
                val ready: (() -> Unit)? = if (next == 0L) null else {
                    { runtime.setCoverage(plan.coverage(heard + choice.window.start)) }
                }
                var attempt = WindowAttempt(choice.window, ready)
                runtime.setAttempt(attempt)
                try {
                    val result = if (config.local) {
                        process(choice.window.row, attempt, next, choice.deferPast)
                    } else retryCaption(changed = { source.changed }, interrupted = { attempt.interrupted }) { retry ->
                        if (retry > 0) {
                            attempt = WindowAttempt(choice.window)
                            runtime.setAttempt(attempt)
                        }
                        source.reconnect()
                        if (attempt.interrupted) throw CancellationException("Window interrupted")
                        process(choice.window.row, attempt, deferPast = choice.deferPast)
                    }
                    val remaining = queue.commit(choice, result)
                    heard.add(choice.window.start)
                    heard.addAll(result.completed)
                    runtime.setCoverage(plan.coverage(heard))
                    publish()
                    if (remaining == 0) break
                } catch (error: Exception) {
                    currentCoroutineContext().ensureActive()
                    if (!attempt.interrupted) throw error
                    // Even an interrupted decoder may already have committed individual rows.
                    runtime.refreshAfterSeek(config.mediaId)
                } finally {
                    interrupted = attempt.interrupted
                    runtime.setAttempt(null)
                }
            }
        }
    }
}

/** A cache hit may complete while status is in flight, even if the response still names this session. */
internal suspend fun awaitCaptionStream(
    token: String, finished: () -> Boolean, interrupted: () -> Boolean,
    status: suspend () -> String, sleep: suspend () -> Unit = { delay(60) },
): Boolean {
    while (!finished()) {
        currentCoroutineContext().ensureActive()
        if (interrupted()) throw CancellationException("Window interrupted")
        val current = status()
        currentCoroutineContext().ensureActive()
        if (finished()) return false
        if (interrupted()) throw CancellationException("Window interrupted")
        if (current == token) return true
        sleep()
    }
    return false
}
