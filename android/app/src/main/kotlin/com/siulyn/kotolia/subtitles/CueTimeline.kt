package com.siulyn.kotolia.subtitles

import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.s
import org.json.JSONObject

/** Rows arrive ordered by start and sequence. End times can cross for overlapping speech. */
internal class CueIndex(rows: List<RowData>) {
    private val starts = LongArray(rows.size) { rows[it].getLong("start") }
    private val ends = LongArray(rows.size) { rows[it].getLong("end") }
    private val latestEnd = ends.copyOf().also {
        for (index in 1 until it.size) it[index] = maxOf(it[index - 1], it[index])
    }

    fun matches(rows: List<RowData>) = rows.size == starts.size && rows.indices.all {
        starts[it] == rows[it].getLong("start") && ends[it] == rows[it].getLong("end")
    }

    fun at(positionMs: Long, offsetMs: Long): CueTimeline.Cursor {
        val now = positionMs - offsetMs
        var lo = 0
        var hi = starts.size
        while (lo < hi) {
            val mid = (lo + hi) ushr 1
            if (starts[mid] <= now) lo = mid + 1 else hi = mid
        }
        var begin = lo
        while (begin > 0 && latestEnd[begin - 1] > now) begin--
        val active = (begin until lo).filter { ends[it] > now }
        val nearest = active.firstOrNull() ?: if (starts.isEmpty()) null else minOf(lo, starts.lastIndex)
        return CueTimeline.Cursor(active, nearest)
    }
}

internal class CueTimeline(val rows: List<RowData>, previous: CueTimeline? = null) {
    val index: CueIndex = previous?.index?.takeIf { it.matches(rows) } ?: CueIndex(rows)

    /** The file itself is bilingual, without any translation made here. */
    val dual by lazy { carriesTwoLanguages(rows) }
    val bilingual by lazy { dual || rows.any { it.s("translation").isNotBlank() } }
    /** Names only help when somebody else is speaking too. */
    val conversation by lazy { rows.distinctBy { it.s("speaker") }.size > 1 }

    data class Cursor(val active: List<Int>, val nearest: Int?)

    fun at(positionMs: Long, offsetMs: Long) = index.at(positionMs, offsetMs)

    fun search(query: String) = if (query.isBlank()) rows else rows.filter {
        it.s("text").contains(query, true) || it.s("translation").contains(query, true)
    }
}

internal fun RowData.editedCue(text: String, translation: String, speaker: String, start: Long, end: Long): RowData {
    val newTranslation = translation.isNotBlank() && translation != s("translation")
    val keepTranslation = newTranslation || text == s("text")
    return JSONObject(toString()).put("text", text)
        .put("translation", if (keepTranslation && translation.isNotBlank()) translation else "")
        .put("edited", if (newTranslation) 1 else optInt("edited", 1))
        .put("speaker", speaker).put("start", start).put("end", end)
}

internal fun RowData.savedCue(speaker: String? = null): RowData {
    if (speaker == null && opt("edited") is Int) return this
    val copy = JSONObject(toString()).put("edited", optInt("edited", 1))
    if (speaker != null) copy.put("speaker", speaker)
    return copy
}

internal fun RowData.editSelection() = arrayOf("run" to s("run"), "translation" to s("translation"))
