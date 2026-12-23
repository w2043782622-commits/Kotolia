package com.siulyn.kotolia.library

import com.siulyn.kotolia.core.SettingsAccess
import com.siulyn.kotolia.core.Settings
import com.siulyn.kotolia.core.set
import com.siulyn.kotolia.core.get
import androidx.core.content.edit
import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.runtime.*
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s
import kotlinx.coroutines.CancellationException

internal val RowData.isShow get() = optBoolean("Folder") && s("Type") == "series"

/** What a picture as wide as the screen should use: the backdrop, and the poster only without one. */
internal val RowData.widePicture get() = s("Backdrop").ifEmpty { s("Poster") }

/** One season with its episodes. A show without seasons is a single one. */
internal class RemoteSeason(val row: RowData) {
    var episodes by mutableStateOf<List<RowData>?>(null)
    var failure by mutableIntStateOf(0)
    /** The part of a long season picked by hand. Until then the page follows what is being watched. */
    var part by mutableStateOf<IntRange?>(null)
}

/** A long season in parts one can take in at a glance. A short rest joins the part before it. */
internal fun episodeParts(count: Int): List<IntRange> {
    val size = when { count <= 18 -> return listOf(0 until count); count <= 120 -> 12; count <= 400 -> 25; else -> 50 }
    val parts = (0 until count step size).map { it until minOf(it + size, count) }
    val rest = parts.last()
    return if (rest.count() > size / 4) parts else parts.dropLast(2) + listOf(parts[parts.size - 2].first..rest.last)
}

/** A show on a media server. Only the season on screen is read. */
internal class RemoteShow(private val store: SettingsAccess, val server: MediaServer, val row: RowData) {
    var seasons by mutableStateOf<List<RemoteSeason>?>(null)
        private set
    var chosen by mutableIntStateOf(0)
        private set
    var failure by mutableIntStateOf(0)
        private set
    /** Where the page stood, for the way back from an episode. */
    val grid = LazyGridState()
    val season get() = seasons?.getOrNull(chosen)
    private val key = Settings.lastSeason(server.id, row.s("ID"))

    fun choose(index: Int) { chosen = index }

    /** Come back to the season last watched here. */
    fun remember() { store.prefs.edit { this[key] = season?.row?.s("ID") } }

    private suspend fun all(id: String): List<RowData> {
        val rows = mutableListOf<RowData>()
        var next = 0
        while (rows.size < 2000) {
            val page = RemoteMedia.list(server, id, next)
            rows += page.list("items")
            if (!page.optBoolean("more")) break
            next = page.optInt("next")
        }
        return rows
    }

    suspend fun load() {
        if (seasons == null) {
            failure = 0
            try {
                val rows = all(row.s("ID"))
                val folders = rows.filter { it.optBoolean("Folder") }
                val loose = rows.filterNot { it.optBoolean("Folder") }
                // Specials are season zero and belong after the story.
                val listed = folders.sortedBy { it.optInt("Season").let { number -> if (number == 0) Int.MAX_VALUE else number } }.map(::RemoteSeason) +
                    if (loose.isEmpty()) emptyList() else listOf(RemoteSeason(row).apply { episodes = loose })
                val last = store.prefs[key]
                chosen = listed.indexOfFirst { it.row.s("ID") == last }.coerceAtLeast(0)
                seasons = listed
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) { failure = serverError(e) }
        }
        val current = season ?: return
        if (current.episodes != null) return
        current.failure = 0
        try { current.episodes = all(current.row.s("ID")).filterNot { it.optBoolean("Folder") } }
        catch (e: CancellationException) { throw e }
        catch (e: Exception) { current.failure = serverError(e) }
    }
}

/** How far an episode has been watched, here or on another device that uses the same server. */
internal fun watchedPart(item: RowData, local: RowData?): Float {
    val duration = local?.optLong("duration") ?: 0L
    val here = if (duration > 0) local!!.optLong("position").toFloat() / duration else 0f
    return (if (here > 0f) here else item.optDouble("Watched", 0.0).toFloat()).coerceIn(0f, 1f)
}

/** Resume the episode in progress. Otherwise start after the last finished one. */
internal fun nextEpisode(episodes: List<RowData>, watched: (RowData) -> Float): RowData? {
    episodes.lastOrNull { watched(it) in .01f..<.95f }?.let { return it }
    val done = episodes.indexOfLast { watched(it) >= .95f }
    return episodes.getOrNull(done + 1) ?: episodes.firstOrNull()
}

/** Outside its show an episode needs the show's name and number to be recognised. */
internal fun RowData.namedEpisode(show: String): RowData =
    if (s("Type") != "episode" || optInt("Episode") <= 0) this
    else RowData(toString()).put("Title", "%s S%02dE%02d %s".format(show, optInt("Season"), optInt("Episode"), s("Title")))
