package com.siulyn.kotolia.library

import com.siulyn.kotolia.core.SeriesRecord
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.s
import java.text.Collator

internal val RowData.collectionId: String get() = s("seriesId").ifEmpty { s("id").ifEmpty { s("title") } }
internal val RowData.isEpisode: Boolean get() = s("seriesId").isNotEmpty() && s("seriesId") != s("id")
internal val RowData.displayTitle: String get() =
    s("seriesTitle").ifBlank { s("title") }.let { if (isEpisode) it else it.withoutVideoExtension() }

/** A file keeps its name in the library. On screen the container it came in is noise. */
internal fun String.withoutVideoExtension(): String =
    if (substringAfterLast('.', "").lowercase() in setOf("mp4", "mkv", "mov", "m4v", "webm")) substringBeforeLast('.').ifBlank { this } else this

private fun RowData.matchesTitle(query: String): Boolean {
    fun matches(text: String) = text.filterNot { it.isWhitespace() }.contains(query, ignoreCase = true)
    if (matches(s("title")) || matches(displayTitle)) return true
    if (!isEpisode) return false
    val number = optInt("episode")
    return listOf("第${number}集", "第${number}話", "第${number}话", "EP$number", "Episode$number")
        .any { matches(displayTitle + it) }
}

internal enum class LibrarySort { Added, Played, Title }

/** Downloads count as local. Streams stay with their server or website. */
internal val RowData.onDevice: Boolean get() = s("kind") != "online_stream"

/** A show occupies one shelf slot. Its most recently watched unfinished episode is the resume target. */
internal class LibraryContents(media: List<RowData>, folder: String, search: String, series: List<SeriesRecord> = emptyList()) {
    val inProgress = mutableListOf<RowData>()
    val videos = mutableListOf<RowData>()
    val counts = mutableMapOf<String, Int>()
    val episodes: Map<String, List<RowData>>
    val emptySeries: List<RowData>
    val isEmpty get() = videos.isEmpty() && emptySeries.isEmpty()

    // Show unfinished titles first. The catalog keeps the complete resume list.
    val featured by lazy {
        val recent = inProgress.sortedByDescending { it.optLong("playedOrder") }.take(5)
        val ids = recent.map { it.collectionId }.toSet()
        recent + videos.asSequence().filterNot { it.collectionId in ids }.take(5 - recent.size)
    }

    // Rank a series by its newest episode or most recent play, independently of the cover.
    fun orderedVideos(order: LibrarySort): List<RowData> {
        if (order == LibrarySort.Title) {
            val collator = Collator.getInstance()
            return videos.sortedWith { a, b -> collator.compare(a.displayTitle, b.displayTitle) }
        }
        val field = if (order == LibrarySort.Played) "playedOrder" else "addedOrder"
        val ranks = episodes.mapValues { (_, rows) -> rows.maxOf { it.optLong(field) } }
        return videos.sortedByDescending { ranks[it.collectionId] }
    }

    fun coverFor(video: RowData): RowData {
        val group = episodes[video.collectionId].orEmpty()
        return group.firstOrNull { it.s("id") == video.s("coverId") } ?: group.firstOrNull() ?: video
    }

    init {
        val query = search.filterNot { it.isWhitespace() }
        val seen = mutableMapOf<String, MutableSet<String>>()
        fun count(group: String, id: String) {
            if (seen.getOrPut(group) { mutableSetOf() }.add(id)) counts[group] = counts.getOrDefault(group, 0) + 1
        }
        val matches = media.filter { item ->
            val group = item.s("folder")
            val favorite = item.optInt("favorite") == 1
            count("all", item.collectionId)
            count(group, item.collectionId)
            if (favorite) count("favorites", item.collectionId)
            (folder == "all" || folder == group || folder == "favorites" && favorite || folder == deviceScope && item.onDevice) &&
                (query.isEmpty() || item.matchesTitle(query))
        }
        emptySeries = series.filter { item ->
            val id = item.id
            if (id in seen["all"].orEmpty()) return@filter false
            val group = item.folder
            val favorite = item.favorite
            count("all", id)
            count(group, id)
            if (favorite) count("favorites", id)
            query.isEmpty() && (folder == "all" || folder == group || folder == "favorites" && favorite)
        }.map { it.row }
        episodes = matches.groupBy { it.collectionId }.mapValues { (_, items) ->
            items.sortedBy { it.optInt("episode", 1) }
        }
        val resumed = mutableSetOf<String>()
        if (query.isEmpty()) for (item in matches) {
            val at = item.optLong("position")
            val total = item.optLong("duration")
            if (at > 0 && (total <= 0 || at < total) && resumed.add(item.collectionId)) inProgress += item
        }
        // Continue watching is a shortcut. The main grid still contains every title.
        for (items in episodes.values) videos += items.first()
    }
}

// Only submitted queries and opened results are recorded. Drafts stay in the dialog.
internal fun List<String>.recordQuery(raw: String): List<String> {
    val term = raw.trim()
    if (term.isEmpty() || term.length > 160) return this
    return (listOf(term) + filterNot { it.equals(term, ignoreCase = true) }).take(10)
}
