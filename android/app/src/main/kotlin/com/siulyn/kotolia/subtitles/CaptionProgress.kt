package com.siulyn.kotolia.subtitles

import com.siulyn.kotolia.core.SubtitleSnapshot
import com.siulyn.kotolia.core.SubtitleCue
import androidx.compose.runtime.*
import com.siulyn.kotolia.core.RowData

/** A seek must not count any of the skipped video as processed. */
internal data class WindowCoverage(
    val completedMs: Long, val durationMs: Long, val open: List<LongRange> = emptyList(),
) {
    /** Finished windows count whole. An open one counts up to the last line written in it. */
    fun heardMs(rows: List<SubtitleCue>): Long {
        if (open.isEmpty() || rows.isEmpty()) return completedMs
        val partial = LongArray(open.size)
        var index = 0
        for (row in rows) {
            val start = row.startMs
            // Core rows are ordered. A caller supplying an earlier row can still update its maximum.
            if (index > 0 && start <= open[index - 1].last) index = 0
            while (index < open.size && open[index].last < start) index++
            val window = open.getOrNull(index) ?: continue
            if (start in window)
                partial[index] = maxOf(partial[index], minOf(window.last + 1, row.endMs) - window.first)
        }
        return (completedMs + partial.sum()).coerceAtMost(durationMs)
    }

    companion object {
        fun measure(ranges: List<LongRange>, durationMs: Long, completed: Set<Long>): WindowCoverage {
            var span = 0L
            var end = 0L
            val open = ArrayList<LongRange>()
            for (window in ranges) {
                if (window.first !in completed) {
                    open.add(window)
                    continue
                }
                val start = maxOf(end, window.first)
                val until = minOf(durationMs, window.last + 1)
                if (until > start) {
                    span += until - start
                    end = until
                }
            }
            return WindowCoverage(span, durationMs, open)
        }
    }
}

/** Listening and translating run side by side: how much was heard, and how much of that can already be read. */
internal data class CaptionLayers(val heardMs: Long, val durationMs: Long, val translated: Int = 0, val required: Int = 0) {
    val translating get() = required > 0
    val listening get() = heardMs < durationMs
    val heardShare get() = if (durationMs > 0) (heardMs.toFloat() / durationMs).coerceIn(0f, 1f) else 0f
    val translatedShare get() = if (translating) heardShare * (translated.toFloat() / required).coerceIn(0f, 1f) else heardShare
}

internal class CaptionProgress {
    var status by mutableStateOf<RowData?>(null)
    var coverage by mutableStateOf<WindowCoverage?>(null)
    /** The version on screen before this work began. Its lines say nothing about the new one. */
    var before by mutableStateOf("")
    var sequential by mutableStateOf(false)
    var sourceComplete by mutableStateOf(false)
    var cloud by mutableStateOf<CloudProgress?>(null)
    var onTimeline: ((SubtitleSnapshot) -> Unit)? = null

    fun reset() {
        status = null
        coverage = null
        before = ""
        sequential = false
        sourceComplete = false
        cloud = null
        onTimeline = null
    }
}
