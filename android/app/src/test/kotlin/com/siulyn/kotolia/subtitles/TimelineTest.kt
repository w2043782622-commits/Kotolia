package com.siulyn.kotolia.subtitles

import com.siulyn.kotolia.core.obj
import com.siulyn.kotolia.core.changedDigest
import org.junit.Assert.*
import org.junit.Test

class TimelineTest {
    private fun row(id: Long, start: Long, end: Long) =
        obj("id" to id, "start" to start, "end" to end, "text" to "source $id", "translation" to "translated $id")

    @Test fun regenerationSelectsOnlyOverlappingWindowsWithOneInitSegment() {
        val request = CueRequest(obj("offset" to 100, "run" to "run", "selectionGeneration" to 3), row(7, 800, 1000))
        val windows = (0..2).map { n ->
            obj("anchor" to n * 1000, "end" to (n + 1) * 1000,
                "parts" to org.json.JSONArray().put(obj("init" to true)).put(obj("sequence" to n)))
        }
        assertEquals(900L, request.start)
        val window = request.window(windows)!!
        assertEquals(0L, window.getLong("anchor"))
        assertEquals(2000L, window.getLong("end"))
        assertEquals(3, window.getJSONArray("parts").length())
        assertNull(request.window(windows.drop(2)))
    }

    @Test fun locateIncludesOverlappingLinesAndAppliesOffset() {
        val timeline = CueTimeline(listOf(row(29, 10, 60), row(34, 10, 40), row(47, 90, 130)))
        assertEquals(CueTimeline.Cursor(listOf(0, 1), 0), timeline.at(20, 10))
        assertEquals(CueTimeline.Cursor(listOf(0), 0), timeline.at(0, -50))
        assertEquals(CueTimeline.Cursor(emptyList(), 0), timeline.at(0, 0))
        assertEquals(CueTimeline.Cursor(emptyList(), 2), timeline.at(60, 0))
        assertEquals(CueTimeline.Cursor(emptyList(), 2), timeline.at(150, 0))
        assertNull(CueTimeline(emptyList()).at(0, 0).nearest)
        assertEquals(34L, timeline.search("TRANSLATED 34").single().getLong("id"))
    }

    @Test fun longVideoSearchAgreesWithLinearReference() {
        val rows = List(3000) { row(it.toLong(), it * 2400L, it * 2400L + if (it % 5 == 0) 7200L else 1200L) }
        val timeline = CueTimeline(rows)
        for (ms in 0L..7200000L step 14621) {
            val active = rows.indices.filter { rows[it].getLong("start") <= ms && ms < rows[it].getLong("end") }
            assertEquals(active, timeline.at(ms, 0).active)
        }
    }

    @Test fun unchangedPayloadSkipsDecodingAndTranslationWritesReuseTheTimeIndex() {
        val first = "timeline-1".toByteArray()
        val previous = changedDigest(null, first)
        assertNotNull(previous)
        assertNull(changedDigest(previous, first.copyOf()))
        assertNotNull(changedDigest(previous, "timeline-2".toByteArray()))
        val timeline = CueTimeline(listOf(row(1, 0, 100), row(2, 100, 200)))
        val translated = CueTimeline(listOf(row(1, 0, 100).put("translation", "new"), row(2, 100, 200)), timeline)
        assertSame(timeline.index, translated.index)
        assertEquals("new", translated.search("new").single().getString("translation"))
        val changed = CueTimeline(listOf(row(1, 0, 130), row(2, 100, 200)), translated)
        assertNotSame(translated.index, changed.index)
        assertEquals(listOf(0, 1), changed.at(105, 0).active)
    }

    @Test fun sourceChangesInvalidateOnlyUnchangedTranslation() {
        val initial = row(1, 0, 100).put("edited", 0)
        val changedSource = initial.editedCue("corrected", "translated 1", "", 0, 100)
        assertEquals("", changedSource.getString("translation"))
        val changedTarget = initial.editedCue("corrected", "new", "", 0, 100)
        assertEquals(1, changedTarget.get("edited"))
        assertEquals("new", changedTarget.getString("translation"))
        assertEquals(0, initial.editedCue("source 1", "translated 1", "A", 10, 110).get("edited"))
        assertEquals(1, row(1, 0, 100).editedCue("source 1", "translated 1", "", 10, 110).get("edited"))
        assertEquals("translated 1", initial.getString("translation"))
    }

    @Test fun intervalsCountOnlyCompletedAudioAndDeduplicateOverlap() {
        fun window(a: Long, b: Long) = obj("anchor" to a, "end" to b)
        val coverage = WindowCoverage.from(
            listOf(window(5_400_000, 5_430_000), window(0, 30_000), window(0, 30_000), window(20_000, 40_000)),
            7_200_000,
        )
        assertEquals(70_000L, coverage.completedMs)
    }

    @Test fun listeningAndTranslatingAreCountedInLayers() {
        fun window(a: Long, b: Long) = obj("anchor" to a, "end" to b)
        fun line(a: Long, b: Long) = obj("start" to a, "end" to b)
        val coverage = WindowCoverage.from(listOf(window(0, 100)), 200, listOf(window(0, 100), window(100, 200)))
        assertEquals(100L, coverage.heardMs(emptyList()))
        assertEquals(150L, coverage.heardMs(listOf(line(10, 90), line(110, 150))))
        assertEquals(200L, coverage.heardMs(listOf(line(110, 150), line(190, 230))))
        assertEquals(.75f, CaptionLayers(150, 200).translatedShare)
        assertEquals(.375f, CaptionLayers(150, 200, 1, 2).translatedShare)
    }

    @Test fun translationIntentCarriesStableCueIdAndDefaultsToPreservingUserEdits() {
        val id = Long.MAX_VALUE - 1L
        assertEquals(id, TranslationIntent(TranslationMode.Line, id).parameters().toMap()["cue"])
        val all = TranslationIntent(TranslationMode.All).parameters().toMap()
        assertEquals(true, all["preserveEdits"])
        assertEquals(false, all["foreignOnly"])
        assertEquals(true, TranslationIntent().foreignOnly)
    }

    @Test fun partialWatchResumeCombinesSpeechAndOnlySelectedTranslationResources() {
        val resume = TranslationIntent()
        val local = resume.resources(watch = true, cloud = false, speakers = 2)
        assertEquals(listOf("vad", "asr", "diarization", "separation", "translation"), local.categories)
        assertEquals(listOf("vad", "asr", "diarization"), resume.resources(true, true, 1).categories)
        assertTrue(TranslationIntent(TranslationMode.Line, 12L).resources(true, true, 2).categories.isEmpty())
        assertEquals(listOf("translation"), TranslationIntent(TranslationMode.All).resources(true, false, 2).categories)
    }

    @Test fun fullTranslationEstimateCountsOnlyUnprotectedTargetRows() {
        val rows = listOf(row(1, 0, 20).put("edited", 1), row(2, 0, 20).put("edited", 0),
            row(3, 20, 40).put("edited", 1).put("translation", ""))
        assertEquals(2, fullTranslationCount(rows, sameTarget = true, preserveEdits = true))
        assertEquals(3, fullTranslationCount(rows, sameTarget = false, preserveEdits = true))
        assertEquals(3, fullTranslationCount(rows, sameTarget = true, preserveEdits = false))
    }

    @Test fun savingAnEditKeepsTheDisplayedSelectionAndUnchangedLineIds() {
        val view = obj("run" to "source-A", "translation" to "version-B")
        assertEquals(mapOf("run" to "source-A", "translation" to "version-B"), view.editSelection().toMap())
        val original = row(12345678901234L, 0, 100).put("edited", 0)
        val renamed = original.savedCue("New name")
        assertEquals(0, renamed.get("edited"))
        assertEquals(12345678901234L, renamed.getLong("id"))
        val manual = renamed.editedCue("source", "new translation", "New name", 0, 100)
        assertEquals(1, manual.get("edited"))
        assertEquals(12345678901234L, manual.getLong("id"))
        assertEquals(1, row(2, 0, 100).savedCue().get("edited"))
    }
}
