package com.siulyn.kotolia.library

import com.siulyn.kotolia.core.LibraryAccess
import com.siulyn.kotolia.core.CoreCommand
import com.siulyn.kotolia.R
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.s

/** IDs, rather than row positions, survive re-sorting of the library during an edit. */
internal fun episodesFor(media: List<RowData>, id: String) =
    media.filter { it.isEpisode && it.collectionId == id }.sortedBy { it.optInt("episode") }

internal fun adjacentEpisode(media: List<RowData>, current: RowData): RowData? {
    if (!current.isEpisode) return null
    val rows = episodesFor(media, current.collectionId)
    val index = rows.indexOfFirst { it.s("id") == current.s("id") }
    return if (index < 0) null else rows.getOrNull(index + 1)
}

internal fun nextNumber(episodes: List<RowData>): String {
    val next = (episodes.maxOfOrNull { it.optInt("episode") } ?: 0) + 1
    return if (next in 1..9999) next.toString() else ""
}

internal fun availableNumbers(episodes: List<RowData>, start: String, count: Int, moving: String? = null): Boolean {
    val first = start.toIntOrNull() ?: return false
    if (count !in 1..9999 || first !in 1..(10000 - count)) return false
    return episodes.none { it.s("id") != moving && it.optInt("episode") in first until first + count }
}

internal fun LibraryAccess.addEpisodes(id: String, ids: List<String>, number: Int) = launch {
    request(CoreCommand.Series.add(id, ids, number))
    reload()
    note = message(R.string.series_added)
}

internal fun LibraryAccess.newSeries(
    name: String, folder: String, initial: String? = null, number: Int = 1, created: (String) -> Unit = {},
) = launch {
    val result = if (initial == null) request(CoreCommand.Series.create(name, folder))
    else request(CoreCommand.Series.create(name, folder, initial, number))
    reload()
    if (initial != null) note = message(R.string.series_added)
    created(result.s("id"))
}
