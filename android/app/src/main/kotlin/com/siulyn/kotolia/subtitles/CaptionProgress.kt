package com.siulyn.kotolia.subtitles

import androidx.compose.runtime.*
import com.siulyn.kotolia.cloud.CloudProgress
import com.siulyn.kotolia.core.RowData

/** A seek must not count any of the skipped video as processed. */
internal data class WindowCoverage(
    val completedMs: Long, val durationMs: Long, val open: List<LongRange> = emptyList(),
) {
    /** Finished windows count whole. An open one counts up to the last line written in it. */
    fun heardMs(rows: List<RowData>): Long = (completedMs + open.sumOf { window ->
        rows.fold(window.first) { end, row ->
            if (row.getLong("start") in window) maxOf(end, minOf(window.last + 1, row.getLong("end"))) else end
        } - window.first
    }).coerceAtMost(durationMs)

    companion object {
        fun from(completed: Collection<RowData>, durationMs: Long, open: Collection<RowData> = emptyList()): WindowCoverage {
            var span = 0L
            var end = 0L
            for (window in completed.sortedBy { it.getLong("anchor") }) {
                val start = maxOf(end, window.getLong("anchor"))
                val until = window.getLong("end").coerceAtMost(durationMs)
                if (until > start) {
                    span += until - start
                    end = until
                }
            }
            // A window whose lines still wait for a translation is worked on again, but it was heard already.
            val heard = completed.mapTo(HashSet()) { it.getLong("anchor") }
            return WindowCoverage(span, durationMs,
                open.filter { it.getLong("anchor") !in heard }.map { it.getLong("anchor") until it.getLong("end") })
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
    var onTimeline: ((RowData) -> Unit)? = null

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
