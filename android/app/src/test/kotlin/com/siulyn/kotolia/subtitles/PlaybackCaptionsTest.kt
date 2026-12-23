package com.siulyn.kotolia.subtitles

import com.siulyn.kotolia.core.SubtitleSnapshot
import com.siulyn.kotolia.core.SubtitleCue
import com.siulyn.kotolia.core.SuggestedAction
import com.siulyn.kotolia.core.list
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PlaybackCaptionsTest {
    @Test fun pollingKeepsSourceVisibleAndSkipsUnchangedCloudResults() {
        val poll = CaptionPollPolicy(true)
        assertEquals(60L, poll.delayMs(true, 401))
        repeat(7) { assertFalse(poll.shouldRead(true, false, false)) }
        assertTrue(poll.shouldRead(true, false, false))
        assertTrue(poll.shouldRead(true, false, true))
        assertEquals(1200L, poll.delayMs(true, 401))
        assertEquals(500L, poll.delayMs(true, 400))
        assertTrue(poll.changed(0))
        assertFalse(poll.changed(0))
        assertTrue(poll.changed(null))
        assertTrue(poll.changed(0))
    }

    @Test fun playbackFiltersLanguagesButRegenerationKeepsTheSelectedLine() {
        val cue = CueRequest(SubtitleSnapshot(), SubtitleCue(JSONObject().put("start", 5).put("end", 10).put("id", 1)))
        val start = CaptionStart(cue.start, bilingual = true, local = true, cue = cue)
        assertFalse(start.foreignOnly)
        assertEquals(CaptionOperation.Regenerate, start.operation)
        assertTrue(CaptionStart(0, bilingual = false, local = false).foreignOnly)
    }

    @Test fun playbackOperationPreservesGenerationAndTranslationPolicy() {
        val flags = listOf(false, true)
        for (cue in flags) for (bilingual in flags) for (local in flags) for (automatic in flags) {
            val operation = CaptionOperation.playback(cue, bilingual, local, automatic)
            assertEquals(!cue, operation.generatesTimeline)
            assertEquals(!cue && !bilingual && (local || automatic), operation.allowsAutoTranslation)
        }
        assertFalse(CaptionOperation.Translate.generatesTimeline)
        assertFalse(CaptionOperation.Translate.allowsAutoTranslation)
    }

    @Test fun sharedPlaybackContract() {
        val input = requireNotNull(javaClass.getResourceAsStream("/caption-scheduling.json"))
        val cases = JSONObject(input.bufferedReader().use { it.readText() })
        for (sample in cases.list("seeks")) {
            assertEquals(sample.getBoolean("seek"),
                isCaptionSeek(sample.getLong("from"), sample.getLong("to"), sample.getLong("elapsed")))
        }
        val plan = requireNotNull(CaptionPlan.decode(cases))
        // The native queue runs the same selection cases in kotolia_audio_tests on each ABI.
        assertEquals(listOf(15000L, 45000L, 60000L), plan.ends)
        for (sample in cases.list("progress")) {
            val anchors = sample.getJSONArray("completed")
            val heard = (0 until anchors.length()).map { anchors.getLong(it) }
            val coverage = plan.coverage(heard.toSet())
            assertEquals(sample.getLong("heard"), coverage.heardMs(sample.list("rows").map(::SubtitleCue)))
        }
    }

    @Test fun captionRecoveryDoesNotRetryExplicitCancellationOrBadMedia() {
        assertTrue(retryableCaptionError(java.net.SocketException()))
        assertTrue(retryableCaptionError(java.io.EOFException()))
        assertFalse(retryableCaptionError(java.util.concurrent.CancellationException()))
        assertFalse(retryableCaptionError(javax.net.ssl.SSLException("Certificate")))
    }

    @Test fun openingOnlyTranslatesExistingTextUnlessRequestedByTheBrowser() {
        assertNull(openingTask(false, false, SuggestedAction.Watch, false))
        assertNull(openingTask(false, false, SuggestedAction.Translate, false))
        assertEquals(PlaybackAction.Translate, openingTask(false, false, SuggestedAction.Translate, true))
        assertEquals(PlaybackAction.Translate, openingTask(false, false, SuggestedAction.Watch, true))
        assertEquals(PlaybackAction.Watch, openingTask(false, true, SuggestedAction.Watch, false))
        assertEquals(PlaybackAction.Watch, openingTask(true, false, SuggestedAction.None, false))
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
