package com.siulyn.kotolia.subtitles

import com.siulyn.kotolia.core.SubtitleVersion
import com.siulyn.kotolia.core.obj
import org.json.JSONArray
import org.junit.Assert.*
import org.junit.Test

class CaptionJobTest {
    private val version = SubtitleVersion(obj(
        "watch" to true, "run" to "source", "edition" to "saved", "watchLanguage" to "ja",
        "recognizedWindows" to JSONArray().put(obj("anchor" to 0, "end" to 1000)),
    ))

    private fun job(options: RecognitionOptions, bilingual: Boolean, cloud: Boolean) = CaptionJob(
        CaptionStart(0, bilingual, local = true), version, options, cloud, "auto", "natural",
        true, "asr", "vad", { check(!cloud && bilingual); "model" }, "cpu", { "" },
    )

    @Test fun resumeKeepsRecognitionIdentityAndLanguage() {
        val resumed = job(RecognitionOptions(), true, true)
        assertEquals("source", resumed.resumeRun)
        assertEquals("saved", resumed.edition)
        assertEquals("ja", resumed.language)
        assertEquals(1, resumed.prior.size)
        assertTrue(resumed.cloud)
        assertFalse(resumed.localTranslation)
    }

    @Test fun freshEditionIgnoresPriorWindowsAndHonorsOverrides() {
        val fresh = job(RecognitionOptions(language = "en", fresh = true), true, false)
        assertEquals("", fresh.resumeRun)
        assertNotEquals("saved", fresh.edition)
        assertTrue(fresh.prior.isEmpty())
        assertEquals("en", fresh.language)
        assertTrue(fresh.localTranslation)
        val original = job(RecognitionOptions(), false, true)
        assertFalse(original.localTranslation || original.cloud)
    }
}
