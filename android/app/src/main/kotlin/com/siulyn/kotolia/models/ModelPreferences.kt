package com.siulyn.kotolia.models

import androidx.core.content.edit
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s

internal fun LibraryStore.reconcileModels() {
    val catalog = models
    if (catalog.isEmpty()) return
    val packs = state.list("modelPacks")
    prefs.edit {
        for (category in listOf("vad", "asr", "translation", "diarization", "separation")) {
            val saved = prefs.getString(category, null) ?: continue
            if (catalog.none { it.s("category") == category && it.s("id") == saved }) remove(category)
        }
        val pack = prefs.getString("modelPack", null)
        if (pack != null && packs.none { it.s("id") == pack }) {
            remove("modelPack")
        }
        val pending = packDownload
        if (pending != null && pending.paused && modelPlan(pending.id) == null) {
            packDownload = null
            remove(SPLIT_PENDING)
            remove("pausedPack")
            remove("packTotal")
            remove("packBytes")
        }
    }
}

internal fun LibraryStore.modelId(category: String): String {
    val defaults = state.optJSONObject("defaults")
    val key =
        when (category) {
            "asr" -> "offlineAsrId"
            "vad" -> "defaultVadId"
            "diarization" -> "diarizationId"
            "separation" -> "separationId"
            else -> "offlineTranslationId"
        }
    val fallback = defaults?.s(key).orEmpty()
    return prefs.getString(category, fallback) ?: fallback
}

internal const val SPLIT_OVERLAP = "splitOverlappingSpeech"

private const val SPLIT_PENDING = "splitOverlapPending"

internal val LibraryStore.splitOverlap: Boolean
    get() = prefs.getBoolean(SPLIT_OVERLAP, false)

internal val List<RowData>.splitsOverlap: Boolean
    get() = any { it.s("category") in setOf("diarization", "separation") }

internal fun LibraryStore.setSplitOverlap(enabled: Boolean) = prefs.edit {
    remove(SPLIT_PENDING)
    putBoolean(SPLIT_OVERLAP, enabled)
}

/**
 * Splitting voices turns on once its models are verified, so a paused or failed download leaves it off.
 * The wish outlives the app, as such a download may be resumed later and from another page.
 */
internal fun LibraryStore.splitOverlapWhenReady(plan: ModelPlan) {
    prefs.edit { putBoolean(SPLIT_PENDING, true) }
    acquireModels(plan)
}

internal fun LibraryStore.finishSplitOverlap(installed: List<RowData>) {
    if (prefs.getBoolean(SPLIT_PENDING, false) && installed.splitsOverlap) setSplitOverlap(true)
}

/**
 * Unfinished subtitles keep the choice they began with, as another one would start a new version
 * without the lines already heard. The setting applies to the next video or a new version.
 */
internal fun LibraryStore.captionSplit(resuming: Boolean = true): Boolean =
    (if (resuming) studio.resumedSplit else null) ?: splitOverlap

internal val RowData.resumedSplit: Boolean?
    get() = if (optBoolean("watch")) optBoolean("watchSplit") else null

internal fun LibraryStore.playbackRequirements(split: Boolean = captionSplit()): List<RowData> {
    val mode = overlapMode(split, playbackDuration > 0)
    return requirements(false, mode > 0, mode == 2)
}

internal fun LibraryStore.requirements(translate: Boolean, people: Boolean, separate: Boolean = false): List<RowData> {
    if (translate && cloud.enabled) return emptyList()
    val mode = if (!people) 0 else if (separate) 2 else 1
    return selectedModels(SubtitleResources(!translate, translate, mode)).missing
}

internal val LibraryStore.translationContext: Int
    get() = prefs.getString("contextLines", null)?.toIntOrNull()?.coerceIn(0, 20) ?: 10

/** Migrate the active provider once. Never silently send a formerly local-only prompt. */
internal fun LibraryStore.shareTranslationSettings() {
    if (prefs.getBoolean("sharedTranslationV1", false)) return
    val legacy = cloud.profile?.takeIf { cloud.enabled }
    prefs.edit {
        if (legacy != null) {
            putString("contextLines", legacy.context.coerceIn(0, 20).toString())
            putBoolean("promptEnabled", legacy.prompt.isNotBlank())
            if (legacy.prompt.isNotBlank()) {
                val previous = prefs.getString("translationPrompt", null)
                if (previous != null && previous != legacy.prompt) putString("previousLocalPrompt", previous)
                putString("translationPrompt", legacy.prompt)
            }
        }
        putBoolean("sharedTranslationV1", true)
    }
}
