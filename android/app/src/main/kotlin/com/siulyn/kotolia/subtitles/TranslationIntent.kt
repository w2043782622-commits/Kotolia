package com.siulyn.kotolia.subtitles

import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.models.*

/** A line override is scoped to the selected version. Only a full retry forks it unconditionally. */
internal enum class TranslationMode(val key: String) {
    Continue("continue"), Line("line"), All("all"),
}

internal data class TranslationIntent(
    val mode: TranslationMode = TranslationMode.Continue,
    val cue: Long? = null,
    val preserveEdits: Boolean = true,
    val instructions: String = "",
    val includeAllLanguages: Boolean = false,
) {
    init { require((mode == TranslationMode.Line) == (cue != null)) }

    val foreignOnly get() = mode == TranslationMode.Continue && !includeAllLanguages
    fun resources(watch: Boolean, cloud: Boolean, speakers: Int) =
        SubtitleResources(watch && foreignOnly, !cloud, speakers)
    fun parameters(): Array<Pair<String, Any>> = buildList<Pair<String, Any>> {
        add("mode" to mode.key)
        add("foreignOnly" to foreignOnly)
        add("preserveEdits" to preserveEdits)
        cue?.let { add("cue" to it) }
    }.toTypedArray()
}

internal fun LibraryStore.translationResources(intent: TranslationIntent, split: Boolean = captionSplit(intent.foreignOnly)) = intent.resources(
    studio.optBoolean("watch"), cloud.enabled, overlapMode(split, playbackDuration > 0),
)

/** Full retries include every language but can carry over edits made in this target language. */
internal fun fullTranslationCount(rows: List<RowData>, sameTarget: Boolean, preserveEdits: Boolean): Int =
    rows.count { !preserveEdits || !sameTarget || it.optInt("edited", 1) != 1 || it.s("translation").isBlank() }
