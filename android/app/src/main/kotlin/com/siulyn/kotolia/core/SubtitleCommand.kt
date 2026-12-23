package com.siulyn.kotolia.core

import org.json.JSONArray

/** Loading and selecting share a wire operation. Only selection sends a run to persist. */
internal sealed class SubtitleCommand(val op: String, vararg val args: Pair<String, Any>) {
    data object Load : SubtitleCommand("studio")
    class Select(run: String, translation: String? = null) : SubtitleCommand(
        "studio", "run" to run, *translation?.let { arrayOf("translation" to it) }.orEmpty(),
    )
    class Save(rows: List<SubtitleCue>, offset: Int) :
        SubtitleCommand("save", "offset" to offset, "rows" to JSONArray(rows.map { it.record }))
    class Import(content: String) : SubtitleCommand("import", "content" to content)
    class Offset(ms: Int) : SubtitleCommand("offset", "offset" to ms)
    class ClearCue(id: Long) : SubtitleCommand("clearCueTranslation", "cue" to id)
    class UndoCue(id: Long) : SubtitleCommand("undoCueTranslation", "cue" to id)
    data object ClearTranslation : SubtitleCommand("clearTranslation")
    data object DeleteTranslation : SubtitleCommand("deleteTranslation")
    data object DeleteRun : SubtitleCommand("deleteRun")
}

/** Preserve fields owned by the core when saving edits, including speaker and overlap metadata. */
@JvmInline
internal value class SubtitleCue(val record: RowData) {
    val id get() = record.getLong("id")
    val startMs get() = record.getLong("start")
    val endMs get() = record.getLong("end")
    val text get() = record.s("text")
    val translation get() = record.s("translation")
    val speaker get() = record.s("speaker")
    val overlap get() = record.optInt("overlap") == 1
    val canUndo get() = record.optInt("canUndo") == 1
    val edited get() = record.optInt("edited", 1) == 1

    fun editedCue(text: String, translation: String, speaker: String, start: Long, end: Long): SubtitleCue {
        val newTranslation = translation.isNotBlank() && translation != this.translation
        val keepTranslation = newTranslation || text == this.text
        return SubtitleCue(RowData(record.toString()).put("text", text)
            .put("translation", if (keepTranslation && translation.isNotBlank()) translation else "")
            .put("edited", if (newTranslation) 1 else record.optInt("edited", 1))
            .put("speaker", speaker).put("start", start).put("end", end))
    }

    fun savedCue(speaker: String? = null): SubtitleCue {
        if (speaker == null && record.opt("edited") is Int) return this
        val copy = RowData(record.toString()).put("edited", record.optInt("edited", 1))
        if (speaker != null) copy.put("speaker", speaker)
        return SubtitleCue(copy)
    }

    companion object {
        fun draft(at: Long): SubtitleCue {
            val start = at.coerceAtLeast(0)
            return SubtitleCue(obj("start" to start, "end" to start + 2000))
        }
    }
}
