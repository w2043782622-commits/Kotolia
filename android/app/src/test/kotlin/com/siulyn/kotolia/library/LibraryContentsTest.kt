package com.siulyn.kotolia.library

import com.siulyn.kotolia.core.obj
import org.junit.Assert.*
import org.junit.Test

class LibraryContentsTest {
    private val movie = obj("title" to "Movie", "position" to 10, "duration" to 20, "favorite" to 1)
    private val stream = obj("title" to "Concert", "position" to 5, "duration" to 0, "folder" to "folder")
    private val ended = obj("title" to "Archive", "position" to 10, "duration" to 10)
    private val videos = listOf(movie, stream, ended)

    @Test fun resumeExcludesFinishedVideosAndTheGridIncludesEveryTitle() {
        val contents = LibraryContents(videos, "all", "")
        assertEquals(listOf(movie, stream), contents.inProgress)
        assertEquals(videos, contents.videos)
        assertEquals(mapOf("all" to 3, "" to 2, "favorites" to 1, "folder" to 1), contents.counts)
    }

    @Test fun featuredPrioritizesRecentProgressAndFillsWithDistinctTitles() {
        val recent = obj("id" to "new", "playedOrder" to 7, "position" to 45)
        val next = obj("id" to "next")
        val extra = obj("id" to "extra")
        val contents = LibraryContents(videos + listOf(recent, next, extra), "all", "")
        assertEquals(listOf(recent, movie, stream, ended, next), contents.featured)
        assertEquals(extra, contents.videos.last())
        assertEquals(listOf(extra), LibraryContents(listOf(extra), "all", "").featured)
        assertTrue(LibraryContents(emptyList(), "all", "").featured.isEmpty())
    }

    @Test fun gridOrderUsesEveryEpisodeWithoutChangingTheSpotlightOrCover() {
        val a = obj("id" to "a", "title" to "Zebra", "favorite" to 1, "addedOrder" to 1, "playedOrder" to 8)
        val b = obj("id" to "b", "seriesId" to "s", "seriesTitle" to "Harbor", "episode" to 1, "addedOrder" to 2)
        val c = obj("id" to "c", "title" to "Air", "addedOrder" to 3, "playedOrder" to 4)
        val d = obj("id" to "d", "seriesId" to "s", "seriesTitle" to "Harbor", "episode" to 2,
            "addedOrder" to 4, "playedOrder" to 6, "position" to 2000)
        val library = LibraryContents(listOf(a, b, c, d), "all", "")
        assertEquals(listOf(b, c, a), library.orderedVideos(LibrarySort.Added))
        assertEquals(listOf(a, b, c), library.orderedVideos(LibrarySort.Played))
        assertEquals(listOf(c, b, a), library.orderedVideos(LibrarySort.Title))
        assertEquals(d, library.featured.first())
    }

    @Test fun allTitlesRemainInTheGridWhenEveryVideoHasProgress() {
        val library = LibraryContents(listOf(movie, stream), "all", "")
        assertTrue(library.showGrid)
        assertEquals(listOf(movie, stream), library.videos)
        assertEquals(library.videos, library.inProgress)
    }

    @Test fun searchAndFolderSelectionKeepAnUnsplitList() {
        val saved = LibraryContents(videos, "favorites", "  mov ")
        assertTrue(saved.inProgress.isEmpty())
        assertEquals(listOf(movie), saved.videos)
        assertTrue(LibraryContents(videos, "folder", "mov").isEmpty)
        assertEquals(listOf(movie, ended), LibraryContents(videos, "", "").videos)
    }

    @Test fun recentQueriesAreTrimmedDeduplicatedAndBounded() {
        val recent = (1..12).fold(emptyList<String>()) { list, i -> list.recordQuery("Movie $i") }
        assertEquals(10, recent.size)
        val updated = recent.recordQuery(" movie 9 ")
        assertEquals("movie 9", updated.first())
        assertFalse(updated.contains("Movie 9"))
        assertEquals(updated, updated.recordQuery("  "))
    }

    @Test fun groupedEpisodesShareOneShelfSlotAndResumeTheLastPlayedEpisode() {
        fun episode(number: Int, position: Int) = obj("id" to "e$number", "seriesId" to "season", "episode" to number,
            "favorite" to 1, "title" to "Show EP.$number", "seriesTitle" to "Show", "position" to position)
        val episodes = listOf(episode(3, 4), episode(1, 15), episode(2, 0))
        val single = LibraryContents(episodes, "all", "Show 第 2 集")
        assertEquals(listOf(episodes[2]), single.episodes["season"])
        val library = LibraryContents(episodes, "all", "")
        assertEquals(listOf(episodes[0]), library.inProgress)
        assertEquals(listOf(episodes[0]), library.featured)
        assertEquals(episodes[1], library.coverFor(episodes[0]))
        assertEquals(episodes[2], library.coverFor(obj("seriesId" to "season", "coverId" to "e2")))
        assertEquals(listOf(episodes[1]), library.videos)
        assertFalse(library.showGrid)
        assertEquals(1, library.counts["favorites"])
        val saved = LibraryContents(episodes, "favorites", "show")
        assertTrue(saved.showGrid)
        assertEquals(listOf(episodes[1]), saved.videos)
        assertEquals(listOf(1, 2, 3), saved.episodes["season"]!!.map { it.optInt("episode") })
    }
}
