package com.siulyn.kotolia.models

import com.siulyn.kotolia.core.ModelRecord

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

internal val ModelHost.supportsLocalTranslation: Boolean
    get() = models.any { it.category == "translation" && !it.unavailable }

internal val ModelHost.supportsTranslation: Boolean
    get() = cloud.enabled || supportsLocalTranslation

internal val ModelHost.translateOnOpen: Boolean
    get() = preferences.translateOnOpen && supportsTranslation

internal val ModelHost.autoTranslateCurrent: Boolean
    get() = translateOnOpen && !subtitleVersion.translationPaused && cloud.paused(subtitleSnapshot, target) == null

internal val ModelHost.preferredStyle: String
    get() = preferences.style

internal fun ModelHost.automaticResources(watch: Boolean) =
    SubtitleResources(watch, !cloud.enabled && autoTranslateCurrent, overlapMode(captionSplit(watch), watch && playbackDuration > 0))

internal fun ModelHost.localResources() =
    SubtitleResources(true, !cloud.enabled && translateOnOpen, overlapMode(splitOverlap))

internal fun ModelHost.selectedModels(resources: SubtitleResources): List<ModelRecord> {
    val catalog = models.associateBy { it.id }
    return resources.categories.mapNotNull { catalog[modelId(it)] }
}

internal val List<ModelRecord>.missing: List<ModelRecord>
    get() = filterNot { it.ready }

internal val List<ModelRecord>.downloadBytes: Long
    get() = missing.sumOf { it.transferBytes }
