package com.siulyn.kotolia.models

import com.siulyn.kotolia.core.SubtitleVersion
import com.siulyn.kotolia.core.ModelRecord
import com.siulyn.kotolia.core.obj
import org.json.JSONArray
import org.junit.Assert.*
import org.junit.Test

class ModelPlanTest {
    private fun model(id: String, ready: Boolean, blocked: Boolean = false): ModelRecord =
        ModelRecord(obj("id" to id, "ready" to ready, "size" to 10L, "unavailable" to blocked,
            "artifacts" to JSONArray().put(obj("installedSizeBytes" to 20L))))

    private val voice = model("speech", true)
    private val text = model("translation", false)
    private val catalog = listOf(voice, text)

    @Test fun overlapChoiceControlsBothDownloadsAndSkipsLiveStreams() {
        fun categories(split: Boolean, seekable: Boolean) =
            SubtitleResources(true, false, overlapMode(split, seekable)).categories
        assertEquals(listOf("vad", "asr"), categories(false, true))
        assertEquals(listOf("vad", "asr"), categories(true, false))
        assertEquals(listOf("vad", "asr", "diarization", "separation"), categories(true, true))
    }

    @Test fun unfinishedSubtitlesKeepTheirOverlapChoice() {
        assertEquals(true, SubtitleVersion(obj("watch" to true, "watchSplit" to true)).resumedSplit)
        assertEquals(false, SubtitleVersion(obj("watch" to true, "watchSplit" to false)).resumedSplit)
        assertNull(SubtitleVersion(obj("watch" to false, "watchSplit" to false)).resumedSplit)
        assertNull(SubtitleVersion(obj()).resumedSplit)
    }

    @Test fun knownOriginalOnlyNeedsTranslation() {
        assertEquals(listOf("translation"), SubtitleResources(false, true, 2).categories)
        assertTrue(SubtitleResources(false, false, 2).categories.isEmpty())
    }

    @Test fun simultaneousSpeechAddsBothResourcesWithoutForcingTranslation() {
        assertEquals(listOf("vad", "asr", "diarization", "separation"), SubtitleResources(true, false, 2).categories)
        assertEquals(listOf("vad", "asr", "translation"), SubtitleResources(true, true, 0).categories)
        assertEquals(listOf("vad", "asr", "diarization"), SubtitleResources(true, false, 1).categories)
    }

    @Test fun preparationResumesWithExactMembersAndNoPreferenceChanges() {
        val key = ModelPlan.prepare(catalog).key
        val resumed = ModelPlan.resolve(key, catalog.reversed(), emptyList())!!
        assertEquals(listOf("speech", "translation"), resumed.members.map { it.id })
        assertFalse(resumed.activate)
        assertEquals(10L, resumed.remaining)
        assertEquals(20L, resumed.space)
        assertNull(ModelPlan.resolve(key, listOf(text), emptyList()))
        assertNull(ModelPlan.resolve(key, listOf(voice, model("translation", false, true)), emptyList()))
    }

    @Test fun legacyPresetAndCustomChoiceCanResume() {
        val daily = obj("id" to "daily", "members" to JSONArray(catalog.map { obj("id" to it.id) }))
        val preset = ModelPlan.resolve("daily", catalog, listOf(daily))!!
        assertTrue(preset.activate)
        assertEquals(10L, preset.remaining)
        val custom = ModelPlan.resolve(ModelPlan.select(voice).key, catalog, emptyList())!!
        assertTrue(custom.activate)
        assertEquals(0L, custom.remaining)
    }
}
