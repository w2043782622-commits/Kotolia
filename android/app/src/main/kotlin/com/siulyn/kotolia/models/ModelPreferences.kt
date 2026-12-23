package com.siulyn.kotolia.models

import com.siulyn.kotolia.core.Settings
import com.siulyn.kotolia.core.get
import com.siulyn.kotolia.core.set
import com.siulyn.kotolia.core.remove
import com.siulyn.kotolia.core.ModelRecord
import androidx.core.content.edit
import com.siulyn.kotolia.core.s

internal fun ModelHost.reconcileModels() {
    val catalog = models
    if (catalog.isEmpty()) return
    val packs = state.modelPacks
    prefs.edit {
        for (category in listOf("vad", "asr", "translation", "diarization", "separation")) {
            val saved = prefs[Settings.model(category)] ?: continue
            if (catalog.none { it.category == category && it.id == saved }) remove(category)
        }
        val pack = prefs[Settings.modelPack]
        if (pack != null && packs.none { it.s("id") == pack }) {
            remove(Settings.modelPack)
        }
        val pending = packDownload
        if (pending != null && pending.paused && modelPlan(pending.id) == null) {
            modelManager.clear()
            remove(Settings.splitOverlapPending)
            remove(Settings.pausedPack)
            remove(Settings.packTotal)
            remove(Settings.packBytes)
        }
    }
}

internal fun ModelHost.modelId(category: String): String {
    val defaults = state.defaults
    val key =
        when (category) {
            "asr" -> "offlineAsrId"
            "vad" -> "defaultVadId"
            "diarization" -> "diarizationId"
            "separation" -> "separationId"
            else -> "offlineTranslationId"
        }
    val fallback = defaults?.s(key).orEmpty()
    return prefs[Settings.model(category)] ?: fallback
}

internal val ModelHost.splitOverlap: Boolean
    get() = prefs[Settings.splitOverlap]

internal val List<ModelRecord>.splitsOverlap: Boolean
    get() = any { it.category in setOf("diarization", "separation") }

internal fun ModelHost.setSplitOverlap(enabled: Boolean) = prefs.edit {
    remove(Settings.splitOverlapPending)
    this[Settings.splitOverlap] = enabled
}

/**
 * Splitting voices turns on once its models are verified, so a paused or failed download leaves it off.
 * The wish outlives the app, as such a download may be resumed later and from another page.
 */
internal fun ModelHost.splitOverlapWhenReady(plan: ModelPlan) {
    prefs.edit { this[Settings.splitOverlapPending] = true }
    acquireModels(plan)
}

internal fun ModelHost.finishSplitOverlap(installed: List<ModelRecord>) {
    if (prefs[Settings.splitOverlapPending] && installed.splitsOverlap) setSplitOverlap(true)
}

/**
 * Unfinished subtitles keep the choice they began with, as another one would start a new version
 * without the lines already heard. The setting applies to the next video or a new version.
 */
internal fun ModelHost.captionSplit(resuming: Boolean = true): Boolean =
    (if (resuming) subtitleVersion.resumedSplit else null) ?: splitOverlap

internal fun ModelHost.playbackRequirements(split: Boolean = captionSplit()): List<ModelRecord> {
    val mode = overlapMode(split, playbackDuration > 0)
    return requirements(false, mode > 0, mode == 2)
}

internal fun ModelHost.requirements(translate: Boolean, people: Boolean, separate: Boolean = false): List<ModelRecord> {
    if (translate && cloud.enabled) return emptyList()
    val mode = if (!people) 0 else if (separate) 2 else 1
    return selectedModels(SubtitleResources(!translate, translate, mode)).missing
}

internal val ModelHost.translationContext: Int
    get() = preferences.contextLines

/** Migrate the active provider once. Never silently send a formerly local-only prompt. */
internal fun ModelHost.shareTranslationSettings() {
    if (prefs[Settings.sharedTranslation]) return
    val legacy = cloud.profile?.takeIf { cloud.enabled }
    prefs.edit {
        if (legacy != null) {
            this[Settings.contextLines] = legacy.context.coerceIn(0, 20).toString()
            this[Settings.promptEnabled] = legacy.prompt.isNotBlank()
            if (legacy.prompt.isNotBlank()) {
                val previous = prefs[Settings.translationPrompt]
                if (previous != null && previous != legacy.prompt) this[Settings.previousLocalPrompt] = previous
                this[Settings.translationPrompt] = legacy.prompt
            }
        }
        this[Settings.sharedTranslation] = true
    }
}
