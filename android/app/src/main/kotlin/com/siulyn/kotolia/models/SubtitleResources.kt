package com.siulyn.kotolia.models

import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s

/** The same capability selection drives the first-play prompt and offline resources. */
internal data class SubtitleResources(
    val needsOriginal: Boolean,
    val needsTranslation: Boolean,
    val speakers: Int,
) {
    val categories: List<String>
        get() = buildList {
            if (needsOriginal) {
                add("vad")
                add("asr")
                if (speakers > 0) add("diarization")
                if (speakers == 2) add("separation")
            }
            if (needsTranslation) add("translation")
        }
}

// Only seekable playback windows support detecting overlapping voices.
internal fun overlapMode(enabled: Boolean, seekable: Boolean = true) = if (enabled && seekable) 2 else 0

internal val LibraryStore.supportsLocalTranslation: Boolean
    get() = models.any { it.s("category") == "translation" && !it.optBoolean("unavailable") }

internal val LibraryStore.supportsTranslation: Boolean
    get() = cloud.enabled || supportsLocalTranslation

internal val LibraryStore.translateOnOpen: Boolean
    get() = autoTranslate && prefs.getString("subtitleMode", "bilingual") != "original" &&
        supportsTranslation

internal val LibraryStore.autoTranslateCurrent: Boolean
    get() = translateOnOpen && !studio.optBoolean("translationPaused") && cloud.paused(studio, target) == null

internal val LibraryStore.preferredStyle: String
    get() = prefs.getString("style", null)?.takeIf { it in setOf("natural", "literal", "compact") } ?: "natural"

internal fun LibraryStore.automaticResources(watch: Boolean) =
    SubtitleResources(watch, !cloud.enabled && autoTranslateCurrent, overlapMode(captionSplit(watch), watch && playbackDuration > 0))

internal fun LibraryStore.localResources() =
    SubtitleResources(true, !cloud.enabled && translateOnOpen, overlapMode(splitOverlap))

internal fun LibraryStore.selectedModels(resources: SubtitleResources): List<RowData> {
    val catalog = models.associateBy { it.s("id") }
    return resources.categories.mapNotNull { catalog[modelId(it)] }
}

internal val RowData.installBytes: Long
    get() = list("artifacts").sumOf { it.optLong("installedSizeBytes") }

internal val List<RowData>.missing: List<RowData>
    get() = filterNot { it.optBoolean("ready") }

internal val List<RowData>.downloadBytes: Long
    get() = missing.sumOf { it.optLong("size") }
