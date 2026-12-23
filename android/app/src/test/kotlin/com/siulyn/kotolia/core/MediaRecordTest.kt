package com.siulyn.kotolia.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class MediaRecordTest {
    @Test fun librarySnapshotKeepsDownloadCountersAndIndependentPageLists() {
        val state = LibrarySnapshot(obj(
            "tasks" to org.json.JSONArray().put(obj("downloaded_bytes" to 5000000000L, "status" to "failed")),
            "bookmarks" to org.json.JSONArray().put(obj("url" to "https://example.org")),
        ))
        assertTrue(state.downloads.single().failed)
        assertEquals(5000000000L, state.downloads.single().bytes)
        assertEquals("https://example.org", state.bookmarks.single().url)
        assertTrue(state.history.isEmpty())
    }

    @Test fun playerHandoffKeepsTheVersionCountAndOnlyClearsWaitForANewEndpoint() {
        val page = MediaRecord(obj("tracks" to 2, "webCaptionSource" to "page", "extra" to 9)).waitingFor("new")
        assertTrue(page.hasSubtitleVersions)
        assertFalse(MediaRecord(obj()).hasSubtitleVersions)
        assertTrue(page.forPlayer(45).isWaitingForCache)
        val player = page.forPlayer(45, "preview")
        assertFalse(player.inlineCaptions)
        assertEquals(45L, player.position)
        assertEquals("preview", player.playbackUrl)
        assertFalse(player.isWaitingForCache)
        assertEquals(9, player.row.getInt("extra"))
        assertTrue(page.inlineCaptions)
    }

    private val next = MediaRecord(obj("id" to "a"))
    private fun source(vararg fields: Pair<String, Any>) =
        MediaRecord(obj("id" to "a", "kind" to "online_stream", *fields))

    @Test fun lateTransferCleanupCannotRemoveTheNextWaitOrPreview() {
        val row = obj("waitingForCache" to "new", "preview" to "active", "position" to 30L)
        val media = MediaRecord(row)
        assertNull(media.finishingWait("old"))
        assertNull(media.detachingPreview("old", 80))
        assertNull(next.detachingPreview("", 80))
        val detached = requireNotNull(media.detachingPreview("active", 80))
        assertEquals(80L, detached.position)
        assertEquals("new", detached.cacheToken)
        assertFalse(detached.row.has("preview"))
        assertFalse(requireNotNull(detached.finishingWait("new")).row.has("waitingForCache"))
        assertEquals("active", media.preview)
        assertEquals(30L, media.position)
    }

    @Test fun historyKeepsTheOriginalRowsAndLargeOrderingValues() {
        val recent = obj("id" to "recent", "playedOrder" to 4294967297L, "hidden" to 1)
        val rows = MediaRecord.history(listOf(obj(), obj("id" to "past", "playedOrder" to 2), recent))
        assertEquals(listOf("recent", "past"), rows.map { it.id })
        assertSame(recent, rows.first().row)
        assertTrue(rows.first().hidden)
    }

    @Test fun onlyTheSameNonLiveTimelineCanContinueInTheNativePlayer() {
        assertTrue(next.continuesTimeline(source(), false))
        assertTrue(next.continuesTimeline(source("kind" to "local", "webCaptionSource" to "page"), false))
        assertFalse(next.continuesTimeline(next, false))
        assertTrue(next.continuesTimeline(next, true))
        assertFalse(next.continuesTimeline(null, true))
        assertFalse(next.continuesTimeline(source("id" to "b"), true))
        assertFalse(next.continuesTimeline(source("webLive" to true), true))
        assertFalse(next.continuesTimeline(source("browserMedia" to true), true))
        assertFalse(source("webLive" to true).continuesTimeline(next, true))
        assertFalse(source("webCaptionSource" to "page").continuesTimeline(next, true))
        val empty = MediaRecord(obj())
        assertFalse(empty.continuesTimeline(empty, true))
    }

    @Test fun nativePreviewExcludesBrowserMediaAndInlineLiveCaptions() {
        assertFalse(next.supportsPreview)
        assertTrue(source().supportsPreview)
        assertTrue(source("webLive" to true).supportsPreview)
        assertTrue(source("webCaptionSource" to "page").supportsPreview)
        assertFalse(source("webLive" to true, "webCaptionSource" to "page").supportsPreview)
        assertFalse(source("browserMedia" to true).supportsPreview)
    }
}
