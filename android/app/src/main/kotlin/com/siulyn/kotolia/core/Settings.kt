package com.siulyn.kotolia.core

import android.content.SharedPreferences

/** One saved option with its key, stored type and default. */
internal class Setting<T>(
    val key: String,
    val default: T,
    private val read: SharedPreferences.(String, T) -> T,
    private val write: SharedPreferences.Editor.(String, T) -> SharedPreferences.Editor,
) {
    fun from(prefs: SharedPreferences) = prefs.read(key, default)
    fun save(editor: SharedPreferences.Editor, value: T) { editor.write(key, value) }
}

internal operator fun <T> SharedPreferences.get(setting: Setting<T>): T = setting.from(this)
internal operator fun <T> SharedPreferences.Editor.set(setting: Setting<T>, value: T) = setting.save(this, value)
internal fun SharedPreferences.Editor.remove(setting: Setting<*>) { remove(setting.key) }

private fun text(key: String, default: String) =
    Setting(key, default, { k, d -> getString(k, null) ?: d }, { k, v -> putString(k, v) })
private fun optionalText(key: String) =
    Setting<String?>(key, null, { k, d -> getString(k, d) }, { k, v -> putString(k, v) })
private fun flag(key: String, default: Boolean) =
    Setting(key, default, { k, d -> getBoolean(k, d) }, { k, v -> putBoolean(k, v) })
private fun whole(key: String, default: Int) =
    Setting(key, default, { k, d -> getInt(k, d) }, { k, v -> putInt(k, v) })
private fun long(key: String) =
    Setting(key, 0L, { k, d -> getLong(k, d) }, { k, v -> putLong(k, v) })
private fun decimal(key: String, default: Float) =
    Setting(key, default, { k, d -> getFloat(k, d) }, { k, v -> putFloat(k, v) })
private fun names(key: String) =
    Setting<Set<String>>(key, emptySet(), { k, d -> getStringSet(k, null) ?: d }, { k, v -> putStringSet(k, v) })

/**
 * Every key in the "options" file. Keys and stored types are a contract with existing installations.
 * Some numbers are saved as text, and an empty default means that the reader chooses a fallback.
 */
internal object Settings {
    val theme = text("theme", "system")

    val language = text("language", "auto")
    val target = text("target", "zh-CN")
    val autoTranslate = flag("autoTranslate", true)
    val subtitleMode = text("subtitleMode", "bilingual")
    val font = text("font", "16")
    val follow = flag("follow", true)
    val style = text("style", "natural")
    val contextLines = text("contextLines", "10")
    val promptEnabled = flag("promptEnabled", false)
    val translationPrompt = optionalText("translationPrompt")
    val previousLocalPrompt = optionalText("previousLocalPrompt")
    val sharedTranslation = flag("sharedTranslationV1", false)

    val modelPack = optionalText("modelPack")
    val pausedPack = optionalText("pausedPack")
    val packTotal = long("packTotal")
    val packBytes = long("packBytes")
    val splitOverlap = flag("splitOverlappingSpeech", false)
    val splitOverlapPending = flag("splitOverlapPending", false)
    val translationBackend = text("translationBackend", "")
    val translationIdleMinutes = text("translationIdleMinutes", "10")
    val prefixCacheMiB = text("prefixCacheMiB", "64")

    val holdSpeed = optionalText("holdSpeed")
    val swipeToSeek = flag("swipeToSeek", true)
    val autoPlayNext = flag("autoPlayNext", true)
    val fullscreenDirection = text("fullscreenDirection", "")
    val autoRotateFullscreen = flag("autoRotateFullscreen", true)
    val captionX = decimal("captionX", .04f)
    val captionY = decimal("captionY", .54f)
    val captionWidth = decimal("captionWidth", .92f)
    val captionHeight = decimal("captionHeight", .42f)

    val videoLimit = whole("videoLimit", 3)
    val segmentLimit = whole("segmentLimit", 6)
    val globalRequestLimit = whole("globalRequestLimit", 32)
    val transientPreview = optionalText("transientPreview")
    val finishedPreview = optionalText("finishedPreview")

    val inlinePlayer = flag("inlinePlayer", true)
    val blockAds = flag("blockAds", false)
    val searchEngine = text("searchEngine", "")
    val exploreTabs = flag("exploreTabs", true)
    val browserTabs = text("browserTabs", "[]")
    val hiddenBookmarks = names("hiddenBookmarks")

    val librarySort = text("librarySort", "")
    val recentQueries = text("libraryRecentQueries", "[]")
    val networkFolder = optionalText("networkFolder")

    /** The chosen model of one category, such as "asr" or "vad". */
    fun model(category: String) = optionalText(category)
    fun lastSeason(server: String, show: String) = optionalText("season:$server:$show")
}

/** Scripts share the options file. Each has a code entry and a separate trust switch. */
internal class ScriptSettings(private val codePrefix: String, private val enabledPrefix: String) {
    fun code(id: String) = text(codePrefix + id, "")
    fun enabled(id: String) = flag(enabledPrefix + id, false)
    fun installed(prefs: SharedPreferences) =
        prefs.all.keys.filter { it.startsWith(codePrefix) }.map { it.removePrefix(codePrefix) }.sorted()
}
