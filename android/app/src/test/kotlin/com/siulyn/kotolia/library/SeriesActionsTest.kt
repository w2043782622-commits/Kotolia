package com.siulyn.kotolia.library

import com.siulyn.kotolia.core.SeriesRecord
import com.siulyn.kotolia.core.obj
import org.junit.Assert.*
import org.junit.Test

class SeriesActionsTest {
    private fun episode(number: Int, series: String = "show") =
        obj("id" to "$series-$number", "seriesId" to series, "title" to "Video $number", "episode" to number)
    private val videos = listOf(episode(3), episode(2, "other"), episode(1))

    @Test fun playbackUsesNumericalOrderWithinOneSeriesOnly() {
        assertSame(videos[0], adjacentEpisode(videos, videos[2]))
        assertNull(adjacentEpisode(videos, videos[0]))
        assertNull(adjacentEpisode(videos, episode(5)))
        assertNull(adjacentEpisode(videos, obj("id" to "one")))
    }

    @Test fun batchDoesNotCollideWithExistingOrOutOfRangeEpisodes() {
        val episodes = episodesFor(videos, "show")
        assertEquals("4", nextNumber(episodes))
        assertTrue(availableNumbers(episodes, "2", 1))
        assertFalse(availableNumbers(episodes, "2", 2))
        assertFalse(availableNumbers(episodes, "9999", 2))
        assertFalse(availableNumbers(episodes, "0", 1))
        assertTrue(availableNumbers(episodes, "1", 1, "show-1"))
        assertFalse(availableNumbers(episodes, "3", 1, "show-1"))
        assertEquals("", nextNumber(listOf(episode(9999))))
    }

    @Test fun reorderMovesStableIdsWithoutDroppingOtherRows() {
        val ids = listOf("a", "b", "c")
        assertEquals(listOf("b", "c", "a"), ids.moveEpisode("a", 2))
        assertEquals(listOf("c", "a", "b"), ids.moveEpisode("c", 0))
        assertSame(ids, ids.moveEpisode("missing", 1))
    }

    @Test fun emptySeriesIsReachableWithoutAddingFakeMediaToThePlaylist() {
        val show = obj("id" to "empty", "title" to "Drama", "favorite" to 1, "folder" to "x")
        val contents = LibraryContents(emptyList(), "favorites", "", listOf(SeriesRecord(show)))
        assertFalse(contents.isEmpty)
        assertTrue(contents.episodes.isEmpty())
        assertEquals(listOf(show), contents.emptySeries)
        assertEquals(1, contents.counts["favorites"])
        assertTrue(LibraryContents(emptyList(), "", "", listOf(SeriesRecord(show))).isEmpty)
        val populated = LibraryContents(videos, "all", "", listOf(SeriesRecord(obj("id" to "show"))))
        assertTrue(populated.emptySeries.isEmpty())
    }
}
