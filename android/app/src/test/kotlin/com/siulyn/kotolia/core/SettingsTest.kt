package com.siulyn.kotolia.core

import androidx.core.content.edit
import com.siulyn.kotolia.MemorySettings
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SettingsTest {
    private val settings = MemorySettings()
    private val prefs = settings.prefs

    @Test fun keysAndStoredTypesMatchExistingInstallations() {
        settings.data.putAll(mapOf(
            "font" to "20", "contextLines" to "4", "translationIdleMinutes" to "30", "videoLimit" to 2,
            "splitOverlappingSpeech" to true, "packTotal" to 9L, "captionX" to .2f, "asr" to "model",
            "season:server:show" to "season",
        ))
        assertEquals("20", prefs[Settings.font])
        assertEquals("4", prefs[Settings.contextLines])
        assertEquals("30", prefs[Settings.translationIdleMinutes])
        assertEquals(2, prefs[Settings.videoLimit])
        assertTrue(prefs[Settings.splitOverlap])
        assertEquals(9L, prefs[Settings.packTotal])
        assertEquals(.2f, prefs[Settings.captionX])
        assertEquals("model", prefs[Settings.model("asr")])
        assertEquals("season", prefs[Settings.lastSeason("server", "show")])
    }

    @Test fun missingValuesUseDefaultsAndRemovalRestoresThem() {
        assertEquals("zh-CN", prefs[Settings.target])
        assertTrue(prefs[Settings.autoTranslate])
        assertNull(prefs[Settings.translationPrompt])
        prefs.edit { this[Settings.translationPrompt] = "" }
        assertEquals("", prefs[Settings.translationPrompt])
        prefs.edit { remove(Settings.translationPrompt) }
        assertNull(prefs[Settings.translationPrompt])
    }

    @Test fun siteScriptsRunOnlyWhenTrusted() {
        prefs.edit { this[siteScripts.code("example.com")] = "code" }
        assertEquals("code", settings.data["webAdapter.example.com"])
        assertEquals("", adapterFor(prefs, "example.com"))
        prefs.edit { this[siteScripts.enabled("example.com")] = true }
        assertEquals("code", adapterFor(prefs, "example.com"))
        assertEquals(listOf("example.com"), siteScripts.installed(prefs))
        assertFalse(prefs[siteScripts.enabled("other.example")])
    }
}
