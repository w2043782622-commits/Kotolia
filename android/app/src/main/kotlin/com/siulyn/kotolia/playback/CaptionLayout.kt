package com.siulyn.kotolia.playback

import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.subtitles.cueText

/** Keep speaker and language rows independent, so a long translation cannot hide a second speaker. */
internal fun captionLines(active: List<RowData>, mode: String, dual: Boolean = false, label: (String) -> String) =
    captionParts(active, mode, dual, label).map { it.text }

/** The language being read leads. Its [original] is set smaller below it. */
internal data class CaptionPart(val text: String, val original: Boolean)

internal fun captionParts(active: List<RowData>, mode: String, dual: Boolean, label: (String) -> String): List<CaptionPart> {
    if (mode == "hidden") return emptyList()
    return buildList {
        for (row in active.take(2)) {
            val speaker = if (active.size > 1) label(row.s("speaker")) else ""
            val text = row.cueText(dual)
            val lines = when (mode) {
                "original" -> listOf(text.original.ifBlank { text.lead })
                "translation" -> listOf(text.lead)
                else -> listOf(text.lead, text.original).filter { it.isNotBlank() }
            }
            lines.forEachIndexed { index, line ->
                val prefix = if (index == 0 && speaker.isNotBlank()) "$speaker  " else ""
                add(CaptionPart(prefix + line.replace('\n', ' ').replace('\r', ' '), index > 0))
            }
        }
    }
}

/** Reserve one line for each track before sharing the rest of the space between wrapped lines. */
internal fun captionBudgets(heights: List<Int>, available: Int, lineHeight: Int): List<Int> {
    if (heights.isEmpty() || available <= 0) return List(heights.size) { 0 }
    val unit = lineHeight.coerceAtLeast(1)
    val minimum = minOf(unit, available / heights.size)
    val budget = IntArray(heights.size) { minimum }
    var remaining = available - minimum * heights.size
    while (remaining >= unit) {
        val waiting = heights.indices.filter { budget[it] < heights[it] }
        if (waiting.isEmpty()) break
        for (row in waiting) {
            if (remaining < unit) break
            budget[row] += unit
            remaining -= unit
        }
    }
    return budget.mapIndexed { index, height ->
        height + remaining / heights.size + if (index < remaining % heights.size) 1 else 0
    }
}
