package com.siulyn.kotolia.core

import com.siulyn.kotolia.MemorySettings
import org.junit.Assert.*
import org.junit.Test

class AppPreferencesTest {
    private val settings = MemorySettings()
    private val preferences = AppPreferences(settings.prefs)

    @Test fun changesToInterfaceLanguageDoNotAlterCaptionChoicesOrEmptyPrompt() {
        assertEquals("zh-CN", preferences.target)
        assertEquals("auto", preferences.language)
        assertEquals(10, preferences.contextLines)
        assertTrue(preferences.translateOnOpen)
        assertEquals("", preferences.prompt("default"))
        settings.data["promptEnabled"] = true
        assertEquals("default", preferences.prompt(" default "))
        settings.data["translationPrompt"] = ""
        settings.data["language"] = "en"
        settings.data["target"] = "ja"
        settings.data["appLanguage"] = "zh-Hans"
        settings.data["contextLines"] = "25"
        settings.data["subtitleMode"] = "original"
        assertEquals("", preferences.prompt("default"))
        assertEquals("ja", preferences.target)
        assertEquals("en", preferences.language)
        assertEquals(20, preferences.contextLines)
        assertTrue(preferences.autoTranslate)
        assertFalse(preferences.translateOnOpen)
    }

    @Test fun legacyAppearanceAndSpeedAreReadFromTheirOriginalKeys() {
        settings.data["theme"] = "Legacy Dark"
        settings.data["holdSpeed"] = "2,5"
        assertEquals("dark", preferences.appearance("Legacy Dark", "Legacy Light"))
        assertEquals("dark", preferences.appearance("Dark", "Light"))
        assertEquals(1, settings.writes)
        assertEquals(2.5f, preferences.holdSpeed)
        settings.data["holdSpeed"] = "-1"
        assertEquals(3f, preferences.holdSpeed)
    }
}
