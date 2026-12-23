package com.siulyn.kotolia.core

import android.content.SharedPreferences
import androidx.core.content.edit

/** Read the existing options file at the point of use. Never derive speech settings from the UI locale. */
internal class AppPreferences(private val prefs: SharedPreferences) {
    val language get() = prefs[Settings.language]
    val target get() = prefs[Settings.target]
    val autoTranslate get() = prefs[Settings.autoTranslate]
    val translateOnOpen get() = autoTranslate && prefs[Settings.subtitleMode] != "original"
    val contextLines get() = prefs[Settings.contextLines].toIntOrNull()?.coerceIn(0, 20) ?: 10
    val style get() = when (val saved = prefs[Settings.style]) {
        "compact", "literal" -> saved
        else -> "natural"
    }
    val holdSpeed get() = prefs[Settings.holdSpeed]?.let(::parsePlaybackSpeed) ?: 3f

    fun prompt(fallback: String): String {
        if (!prefs[Settings.promptEnabled]) return ""
        return (prefs[Settings.translationPrompt] ?: fallback).trim()
    }

    // Only installations predating the stable names have localized values.
    fun appearance(legacyDark: String, legacyLight: String): String {
        val saved = prefs[Settings.theme]
        val value = when (saved) {
            legacyDark -> "dark"
            legacyLight -> "light"
            "dark", "light" -> saved
            else -> "system"
        }
        if (value != saved) prefs.edit { this[Settings.theme] = value }
        return value
    }
}
