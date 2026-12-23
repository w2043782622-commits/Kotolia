package com.siulyn.kotolia.core


/** Rows arrive ordered by start and sequence. End times can cross for overlapping speech. */
internal class CueIndex(rows: List<SubtitleCue>) {
    private val starts = LongArray(rows.size) { rows[it].startMs }
    private val ends = LongArray(rows.size) { rows[it].endMs }
    private val latestEnd = ends.copyOf().also {
        for (index in 1 until it.size) it[index] = maxOf(it[index - 1], it[index])
    }

    fun matches(rows: List<SubtitleCue>) = rows.size == starts.size && rows.indices.all {
        starts[it] == rows[it].startMs && ends[it] == rows[it].endMs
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

internal class CueTimeline(records: List<RowData>, previous: CueTimeline? = null) {
    val rows = records.map(::SubtitleCue)
    val index: CueIndex = previous?.index?.takeIf { it.matches(rows) } ?: CueIndex(rows)

    /** The file itself is bilingual, without any translation made here. */
    val dual by lazy { carriesTwoLanguages(rows) }
    val bilingual by lazy { dual || rows.any { it.translation.isNotBlank() } }
    /** Names only help when somebody else is speaking too. */
    val conversation by lazy { rows.distinctBy { it.speaker }.size > 1 }

    data class Cursor(val active: List<Int>, val nearest: Int?)

    fun at(positionMs: Long, offsetMs: Long) = index.at(positionMs, offsetMs)

    fun search(query: String) = if (query.isBlank()) rows else rows.filter {
        it.text.contains(query, true) || it.translation.contains(query, true)
    }
}
