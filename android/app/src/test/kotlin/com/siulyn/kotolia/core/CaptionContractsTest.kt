package com.siulyn.kotolia.core

import org.json.JSONArray
import org.junit.Assert.*
import org.junit.Test

class CaptionContractsTest {
    @Test fun snapshotDistinguishesUnloadedFromEmptyAndKeepsUnknownActionsInert() {
        assertFalse(SubtitleSnapshot().isLoaded)
        val snapshot = SubtitleSnapshot(obj("rows" to JSONArray(), "offset" to -350, "playbackAction" to "future"))
        assertTrue(snapshot.isLoaded)
        assertTrue(snapshot.timeline.rows.isEmpty())
        assertEquals(-350L, snapshot.offsetMs)
        assertEquals(SuggestedAction.Unknown, snapshot.version.playbackAction)
        assertEquals(SuggestedAction.Watch, SubtitleVersion(obj("playbackAction" to "watch")).playbackAction)
    }

    @Test fun playbackVersionUsesTheSelectedStyleAndOnlyTranslatesPendingText() {
        val versions = JSONArray(listOf(obj("id" to "a"), obj("id" to "b", "prompt_style" to "custom")))
        val view = obj("versions" to versions, "translation" to "b", "needsTranslation" to true)
        assertEquals("custom", SubtitleVersion(view).selectedStyle)
        assertTrue(SubtitleVersion(view).pendingTranslation)
        assertFalse(SubtitleVersion(view.put("watch", true)).pendingTranslation)
        assertFalse(SubtitleVersion(view.put("watch", false).put("translationPaused", true)).pendingTranslation)
        assertNull(SubtitleVersion(view.put("translation", "a")).selectedStyle)
    }

    @Test fun loadingNeverSelectsAndSelectionPreservesAnOmittedTranslation() {
        assertTrue(SubtitleCommand.Load.args.isEmpty())
        assertEquals("studio", SubtitleCommand.Select("run").op)
        assertEquals(mapOf("run" to "run"), SubtitleCommand.Select("run").args.toMap())
        assertEquals("", SubtitleCommand.Select("run", "").args.toMap()["translation"])
        assertEquals(0L, SubtitleVersion(obj()).selectionGeneration)
        assertEquals(4294967297L, SubtitleVersion(obj("selectionGeneration" to 4294967297L)).selectionGeneration)
    }

    @Test fun boundaryValidationAndSparseReplies() {
        assertNull(CaptionWindow.decode(obj("end" to 10)))
        assertNull(CaptionWindow.decode(obj("anchor" to 10, "end" to 10)))
        val row = obj("anchor" to 10, "end" to 20, "extra" to true)
        val window = requireNotNull(CaptionWindow.decode(row))
        assertSame(row, window.row)
        assertTrue(window.contains(10))
        assertFalse(window.contains(20))
        assertTrue(WindowResult(obj("deferred" to true)).completed.isEmpty())
        assertTrue(WindowResult(obj("prefetched" to true)).completed.isEmpty())
        val cached = JSONArray(listOf(obj(), obj("anchor" to -1), obj("anchor" to 0)))
        assertEquals(listOf(0L), WindowResult(obj("cached" to true, "completed" to cached)).completed)
        assertEquals(listOf(10L), WindowResult(obj("completed" to JSONArray(listOf(row)))).completed)
        val version = SubtitleVersion(obj("watch" to true, "run" to "source"))
        assertEquals("source", version.resumeRun(false))
        assertEquals("", version.resumeRun(true))
    }

    @Test fun cloudRecognitionCannotLeakLocalTranslationOptions() {
        val request = CaptionRequest(
            "video", false, "ts", "asr", "vad", "edition", true, false, false, true,
            "ja", "en", "natural", false, "model", "gpu", "instructions", 2, "key", 2, false, 0, null,
        )
        assertEquals("listen", request.operation)
        val args = request.arguments("session", 40, 30, 60, 0, false, true, JSONArray()).toMap()
        assertEquals("", args["llm"])
        assertEquals("", args["translationPrompt"])
        assertEquals("cpu", args["translationBackend"])
        assertEquals(0, args["contextLines"])
        assertEquals(true, args["overlapOnly"])
        assertEquals(false, args["explicit"])
        assertFalse(args.containsKey("regenerate"))
    }
}
