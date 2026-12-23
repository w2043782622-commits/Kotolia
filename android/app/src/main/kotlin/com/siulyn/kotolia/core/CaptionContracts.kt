package com.siulyn.kotolia.core

import org.json.JSONArray

internal enum class SuggestedAction { Watch, Translate, None, Unknown }

internal class SubtitleTrack(private val row: RowData) {
    val index get() = if (row.has("index")) row.getInt("index") else null
    val language = row.s("language")
    val url = row.s("url")
    val picture = row.optInt("picture") == 1
    val forced = row.optInt("forced") == 1
    val key = if (row.has("index")) row.optInt("index").toString() else language
}

internal class SubtitleRun(row: RowData) {
    val id = row.s("id")
    val name = row.s("name")
    val trackKey = row.s("track")
    val completedWatch = row.optInt("watch") == 1 && row.s("status") == "done"
    val fromTrack get() = name == "Video subtitles"
}

@JvmInline
internal value class TranslationVersion(private val row: RowData) {
    val id get() = row.s("id")
    val name get() = row.s("name")
    val target get() = row.s("target_lang")
    val style get() = row.s("prompt_style")
    val cloud get() = row.optInt("cloud") == 1
    val cpuFallback get() = row.optInt("cpuFallback") == 1
    val requestedBackend get() = row.s("requestedBackend")
    val contextLines get() = row.optInt("contextLines")
    val customPrompt get() = row.optInt("customPrompt") == 1
}

internal class SubtitleVersion(private val view: RowData) {
    val run = view.s("run")
    val translation = view.s("translation")
    val edition = view.s("edition")
    val resumable = view.optBoolean("watch")
    val selectionGeneration = view.optLong("selectionGeneration")
    val resumedSplit = if (resumable) view.optBoolean("watchSplit") else null
    val watchLanguage = view.s("watchLanguage")
    val playbackAction = when (view.s("playbackAction")) {
        "watch" -> SuggestedAction.Watch
        "translate" -> SuggestedAction.Translate
        "none" -> SuggestedAction.None
        else -> SuggestedAction.Unknown
    }
    val translationPaused = view.optBoolean("translationPaused")
    val needsTranslation = view.optBoolean("needsTranslation")
    val pendingTranslation = !resumable && !translationPaused && needsTranslation
    val recognizedWindows get() = view.list("recognizedWindows")
    val translations by lazy { view.list("versions").map(::TranslationVersion) }
    val selectedTranslation get() = translations.firstOrNull { it.id == translation }
    val selectedStyle get() = selectedTranslation?.style?.ifEmpty { null }

    fun resumeRun(fresh: Boolean) = if (resumable && !fresh) run else ""
    fun selection() = arrayOf("run" to run, "translation" to translation)
}

/** A VOD interval is half open. Segment URLs remain in the original platform record. */
internal class CaptionWindow private constructor(val start: Long, val end: Long, val row: RowData) {
    fun contains(ms: Long) = ms >= start && ms < end

    companion object {
        fun decode(row: RowData): CaptionWindow? {
            val start = row.optLong("anchor", -1L)
            val end = row.optLong("end", -1L)
            return if (start >= 0 && end > start) CaptionWindow(start, end, row) else null
        }
    }
}

internal class WindowResult(val row: RowData) {
    val deferred = row.optBoolean("deferred")
    // A missing anchor must never be mistaken for the first window.
    val completed = row.list("completed").mapNotNull { entry ->
        entry.optLong("anchor", -1L).takeIf { it >= 0L }
    }
}

internal class CaptionRequest(
    val mediaId: String, val local: Boolean, val format: String, val model: String, val vad: String,
    val edition: String, val overlap: Boolean, val pipeline: Boolean, val automatic: Boolean,
    val foreignOnly: Boolean, val language: String, val target: String, val style: String,
    val localTranslation: Boolean, val llm: String, val backend: String, val prompt: String,
    val context: Int, val fingerprint: String, val windowCount: Int, val fromStream: Boolean,
    val rangeLength: Long, val regenerate: RowData?,
) {
    val operation get() = if (local) "watch" else "listen"

    fun arguments(
        session: String, priority: Long, anchor: Long, end: Long, nextEnd: Long, deferPast: Boolean,
        preview: Boolean, windowEnds: JSONArray,
    ): Array<Pair<String, Any>> = arrayOf(
        "id" to mediaId, "session" to session, "position" to priority, "deferPast" to deferPast,
        "format" to format, "anchor" to anchor, "model" to model, "vad" to vad,
        "overlapOnly" to (windowCount > 0 && overlap), "pipeline" to pipeline,
        "edition" to edition, "nextWindowEnd" to nextEnd, "llm" to if (localTranslation) llm else "",
        "style" to style, "foreignOnly" to foreignOnly, "explicit" to (!automatic && localTranslation),
        "vodKey" to fingerprint, "preview" to preview, "windowCount" to windowCount,
        "windowEnd" to end, "windowEnds" to windowEnds, "fromStream" to fromStream,
        "rangeLength" to rangeLength, "contextLines" to if (localTranslation) context else 0,
        "translationBackend" to if (localTranslation) backend else "cpu",
        "translationPrompt" to if (localTranslation) prompt else "", "language" to language, "target" to target,
        *(if (regenerate != null) arrayOf("regenerate" to regenerate) else emptyArray()),
    )
}
