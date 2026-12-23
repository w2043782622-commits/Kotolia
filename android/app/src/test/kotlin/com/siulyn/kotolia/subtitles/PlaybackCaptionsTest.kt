package com.siulyn.kotolia.subtitles

import com.siulyn.kotolia.core.obj
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PlaybackCaptionsTest {
    @Test fun delayedFastPlaybackAndRealSeeks() {
        assertFalse(isCaptionSeek(29400, 32400, 1000))
        assertTrue(isCaptionSeek(29400, 42400, 200))
        assertTrue(isCaptionSeek(32400, 29400, 100))
        assertFalse(isCaptionSeek(32400, 32100, 100))
    }

    @Test fun windowsFollowThePlayheadBeforeBackfill() {
        val windows = listOf(obj("anchor" to 0, "end" to 15000), obj("anchor" to 30000, "end" to 45000),
            obj("anchor" to 45000, "end" to 60000))
        assertEquals(1, nextCaptionWindow(windows, 17000))
        assertEquals(1, nextCaptionWindow(windows, 44999))
        assertEquals(2, nextCaptionWindow(windows, 45000))
        assertEquals(0, nextCaptionWindow(windows, 60000))
    }

    @Test fun captionRecoveryDoesNotRetryExplicitCancellationOrBadMedia() {
        assertTrue(retryableCaptionError(java.net.SocketException()))
        assertTrue(retryableCaptionError(java.io.EOFException()))
        assertFalse(retryableCaptionError(java.util.concurrent.CancellationException()))
        assertFalse(retryableCaptionError(javax.net.ssl.SSLException("Certificate")))
    }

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
