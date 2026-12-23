package com.siulyn.kotolia.subtitles

import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.s

/** What a line says. [lead] is read first, and [original] is empty when there is only one language. */
internal data class CueText(val lead: String, val original: String)

/**
 * A translation leads its source. Files that already carry two languages in one line, as fan subtitles do,
 * are read the same way when [dual] is set. Everything else is a single language.
 */
internal fun RowData.cueText(dual: Boolean): CueText {
    val source = s("text").trim()
    val translation = s("translation").trim()
    if (translation.isNotEmpty()) return CueText(translation, if (translation == source) "" else source)
    return (if (dual) twoLanguages(source) else null) ?: CueText(source, "")
}

/** One odd line does not make a file bilingual, so at least half of them have to agree. */
internal fun carriesTwoLanguages(rows: List<RowData>): Boolean {
    if (rows.isEmpty() || rows.any { it.s("translation").isNotBlank() }) return false
    return rows.count { twoLanguages(it.s("text")) != null } * 2 >= rows.size
}

/** Lines in one kind of script followed by lines in another, such as Chinese above English. */
internal fun twoLanguages(text: String): CueText? {
    val lines = text.lines().map { it.trim() }.filter { it.isNotEmpty() }
    if (lines.size < 2) return null
    val scripts = lines.map(::isEastAsian)
    val turn = scripts.indexOfFirst { it != scripts.first() }
    if (turn < 0 || null in scripts || scripts.drop(turn).any { it != scripts[turn] }) return null
    return CueText(lines.take(turn).joinToString("\n"), lines.drop(turn).joinToString("\n"))
}

/** Null when a line has no letters to judge by. Names in Latin letters are common in Chinese and Japanese text. */
private fun isEastAsian(line: String): Boolean? {
    var eastern = 0
    var other = 0
    line.codePoints().forEach { code ->
        if (Character.isLetter(code)) when (Character.UnicodeScript.of(code)) {
            Character.UnicodeScript.HAN, Character.UnicodeScript.HIRAGANA, Character.UnicodeScript.KATAKANA,
            Character.UnicodeScript.HANGUL -> eastern++
            else -> other++
        }
    }
    return if (eastern + other == 0) null else eastern * 4 >= other
}
