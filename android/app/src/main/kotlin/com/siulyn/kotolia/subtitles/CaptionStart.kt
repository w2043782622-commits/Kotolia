package com.siulyn.kotolia.subtitles

/** Options that may override the saved recognition settings. */
internal data class RecognitionOptions(
    val language: String? = null,
    val style: String? = null,
    val split: Boolean? = null,
    val fresh: Boolean = false,
)

internal class CaptionStart(
    val position: Long,
    val bilingual: Boolean,
    val local: Boolean,
    val automatic: Boolean = false,
    val cue: CueRequest? = null,
) {
    val foreignOnly get() = cue == null
    val operation get() = CaptionOperation.playback(
        regenerating = cue != null, bilingual = bilingual, local = local, automatic = automatic,
    )
}
