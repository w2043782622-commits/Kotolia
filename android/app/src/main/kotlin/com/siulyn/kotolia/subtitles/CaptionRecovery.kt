package com.siulyn.kotolia.subtitles

import com.siulyn.kotolia.core.CaptionWindow
import com.siulyn.kotolia.core.CoreFailure
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.list
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive

internal fun retryableCaptionError(error: Exception) =
    (error as? CoreFailure)?.code == "audio_decode_failed" ||
        error is java.io.IOException && error !is javax.net.ssl.SSLException &&
        error !is java.net.ProtocolException && error !is java.io.FileNotFoundException

internal fun checkCaptionResponse(code: Int) {
    if (code == 408 || code == 429 || code in 500..599) throw java.io.IOException("Temporary audio failure")
}

/** Retry only a transient read or an expired preview. Stop and seek outrank every retry. */
internal suspend fun <T> retryCaption(
    changed: () -> Boolean, interrupted: () -> Boolean = { false },
    sleep: suspend (Long) -> Unit = { delay(it) }, attempt: suspend (Int) -> T,
): T {
    var index = 0
    while (true) {
        currentCoroutineContext().ensureActive()
        if (interrupted()) throw CancellationException("Window interrupted")
        try {
            return attempt(index)
        } catch (error: Exception) {
            currentCoroutineContext().ensureActive()
            if (error is CancellationException || interrupted() || index >= 2 ||
                (!retryableCaptionError(error) && !changed())) throw error
            sleep(350L * ++index)
        }
    }
}

/** Only matching boundaries restore recognition. Translation still needs core confirmation. */
internal class CaptionPlan private constructor(
    val windows: List<CaptionWindow>, val length: Long, private val fragmented: Boolean,
) {
    val ends = windows.map { it.end }
    private val ranges = windows.map { it.start until it.end }
    fun coverage(completed: Set<Long>) = WindowCoverage.measure(ranges, ends.lastOrNull() ?: 0L, completed)

    fun matches(other: CaptionPlan) = length == other.length && fragmented == other.fragmented &&
        windows.size == other.windows.size && windows.indices.all {
            windows[it].start == other.windows[it].start && windows[it].end == other.windows[it].end
        }

    fun recognized(prior: List<RowData>): Set<Long> {
        val seen = prior.associate { it.optLong("anchor", -1) to it.optLong("end", -1) }
        return windows.filter { seen[it.start] == it.end }.mapTo(mutableSetOf()) { it.start }
    }

    companion object {
        fun decode(input: RowData?): CaptionPlan? {
            val windows = input?.list("windows").orEmpty().map { CaptionWindow.decode(it) ?: return null }
            if ((1 until windows.size).any { windows[it].start < windows[it - 1].end }) return null
            return CaptionPlan(windows, input?.optLong("length") ?: 0L, input?.optBoolean("fragmented") == true)
        }
    }
}
