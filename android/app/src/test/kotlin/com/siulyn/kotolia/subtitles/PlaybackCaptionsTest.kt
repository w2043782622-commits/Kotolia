package com.siulyn.kotolia.subtitles

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PlaybackCaptionsTest {
    @Test fun openingOnlyTranslatesExistingTextUnlessRequestedByTheBrowser() {
        assertNull(openingTask(false, false, "watch", false))
        assertNull(openingTask(false, false, "translate", false))
        assertEquals("translate", openingTask(false, false, "translate", true))
        assertEquals("translate", openingTask(false, false, "watch", true))
        assertEquals("watch", openingTask(false, true, "watch", false))
        assertEquals("watch", openingTask(true, false, "none", false))
    }

    @Test fun waitsForReadinessAndRunsOncePerSelection() {
        val policy = PlaybackCaptions()
        policy.select(false)
        assertFalse(policy.consume(playing = true, ready = false))
        assertTrue(policy.consume(playing = false, ready = true))
        assertFalse(policy.consume(playing = true, ready = true))
        policy.select(true)
        assertFalse(policy.consume(playing = false, ready = true))
        policy.stop()
        assertFalse(policy.consume(playing = true, ready = true))
    }

    @Test fun importedTracksCanTranslateWhilePausedButLiveRecognitionDoesNotRestart() {
        val policy = PlaybackCaptions()
        policy.sourceReady(false)
        assertFalse(policy.consume(false, true))
        policy.sourceReady(true)
        assertTrue(policy.consume(false, true))
        policy.afterRecognition(translate = true, live = true)
        assertFalse(policy.consume(true, true))
        policy.afterRecognition(translate = true, live = false)
        assertTrue(policy.consume(false, true))
    }
}
