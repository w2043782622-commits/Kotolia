package com.siulyn.kotolia.subtitles

import com.siulyn.kotolia.core.SubtitleSnapshot
import com.siulyn.kotolia.core.SubtitleTrack
import com.siulyn.kotolia.core.obj
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import org.json.JSONArray
import org.junit.Assert.*
import org.junit.Test

class SessionTest {
    @Test fun zeroIndexAndNetworkLanguageResolveDifferentSavedRuns() {
        val tracks = listOf(obj("index" to 0), obj("index" to 1, "picture" to 1), obj("language" to "ja")).map(::SubtitleTrack)
        val runs = JSONArray(listOf("0", "ja").map { obj("id" to it, "track" to it, "name" to "Video subtitles") })
        val snapshot = SubtitleSnapshot(obj("runs" to runs, "run" to "ja"))
        val sources = subtitleSources(snapshot, tracks, null) { kind, detail -> "$kind $detail" }
        assertEquals(listOf("0", null, "ja"), sources.map { it.run })
        assertEquals(listOf(false, false, true), sources.map { it.selected })
        assertEquals(listOf(false, true, false), subtitleSources(snapshot, tracks, "1") { _, d -> d }.map { it.selected })
    }

    @Test fun automaticFallbackStopsWhenTheOriginalSelectionReturns() = runBlocking {
        val session = SubtitleSession()
        val waiting = CompletableDeferred<Unit>()
        val tracks = listOf(obj("picture" to 1), obj("forced" to 1), obj("index" to 3), obj("index" to 4)).map(::SubtitleTrack)
        val attempts = mutableListOf<Int>()
        val pending = launch(start = CoroutineStart.UNDISPATCHED) {
            session.trySuggestedTracks(session.revision, tracks) {
                attempts.add(requireNotNull(it.index))
                waiting.await()
                false
            }
        }
        assertEquals(listOf(3), attempts)
        session.reset()
        session.reset()
        waiting.complete(Unit)
        pending.join()
        assertEquals(listOf(3), attempts)
        attempts.clear()
        session.trySuggestedTracks(session.revision, tracks) {
            attempts.add(requireNotNull(it.index))
            if (requireNotNull(it.index) == 3) throw java.io.IOException()
            true
        }
        assertEquals(listOf(3, 4), attempts)
    }

    @Test fun manualTrackSelectionPreservesZeroAndLargeGenerations() {
        val automatic = obj(*trackSelection(null))
        assertFalse(automatic.getBoolean("manualTrack"))
        assertFalse(automatic.has("selectionGeneration"))
        for (generation in listOf(0L, 4_294_967_297L)) {
            val request = obj(*trackSelection(generation))
            assertTrue(request.getBoolean("manualTrack"))
            assertEquals(generation, request.getLong("selectionGeneration"))
        }
    }

    @Test fun snapshotsDistinguishLoadingFromEmptyAndPreserveEditedRows() {
        val loading = SubtitleSnapshot(obj("run" to "old"))
        assertFalse(loading.isLoaded)
        val empty = SubtitleSnapshot(obj("rows" to JSONArray()), previous = loading.timeline)
        assertTrue(empty.isLoaded)
        assertNull(empty.timeline.at(100, 0).nearest)
        val row = obj("id" to 7, "start" to 50, "end" to 150, "text" to "Manual", "edited" to 1)
        val edited = SubtitleSnapshot(obj("run" to "new", "rows" to JSONArray().put(row)), previous = empty.timeline)
        assertEquals(listOf(0), edited.timeline.at(100, 0).active)
        assertEquals(1, edited.timeline.search("Manual").single().record.getInt("edited"))
        assertFalse(loading.isLoaded)
    }

    @Test fun clearingPicturesAndChangingMediaDropEphemeralCues() {
        val session = SubtitleSession()
        val picture = obj("start" to 100, "end" to 200)
        val revision = session.revision
        session.showPictures("bitmap", listOf(picture))
        assertSame(picture, session.pictureCues.single())
        session.clearPictures()
        assertTrue(session.pictureTrack.isEmpty() && session.pictureCues.isEmpty())
        session.showPictures("bitmap", listOf(picture))
        session.reset()
        assertTrue(session.revision > revision)
        assertTrue(session.pictureTrack.isEmpty() && session.pictureCues.isEmpty())
        assertFalse(session.snapshot.isLoaded)
    }

    @Test fun confirmedReadWinsAndReselectionInvalidatesBoth() = runBlocking {
        val reads = SubtitleReads()
        val delayed = CompletableDeferred<String>()
        var displayed = ""
        val poll = launch(start = CoroutineStart.UNDISPATCHED) {
            val token = requireNotNull(reads.begin(false))
            val snapshot = delayed.await()
            if (reads.accepts(token)) displayed = snapshot
            reads.finish(token)
        }
        assertNull(reads.begin(false))
        val confirmation = requireNotNull(reads.begin(true))
        displayed = "confirmed"
        delayed.complete("stale")
        poll.join()
        assertEquals("confirmed", displayed)
        assertTrue(reads.accepts(confirmation))
        reads.invalidate()
        reads.invalidate()
        val next = requireNotNull(reads.begin(false))
        assertFalse(reads.accepts(confirmation))
        reads.finish(confirmation)
        assertTrue(reads.accepts(next))
    }

    @Test fun clockAppliesOffsetOnceAndThrottlesOnlyForwardSamples() {
        val clock = PlaybackClock()
        clock.select(31000, 60000)
        assertTrue(clock.recordOnce())
        assertFalse(clock.recordOnce())
        assertEquals(29000L, clock.captionPosition(2000))
        assertEquals(32000L, clock.captionPosition(-1000))
        clock.follow("first", 29000)
        assertNull(clock.priority(29249, false))
        assertEquals(1L, clock.priority(29250, false)?.revision)
        assertEquals(2L, clock.priority(29249, false)?.revision)
        assertTrue(clock.sample(900, 60000, 100))
        assertEquals(0L, clock.captionPosition(2000))
        assertEquals("first", clock.priority(0, true)?.session)
        clock.stopFollowing()
        assertNull(clock.priority(3000, true))
        clock.select(0, 12000)
        assertTrue(clock.recordOnce())
        assertEquals(12000L, clock.duration)
    }
}
