package com.siulyn.kotolia.subtitles

import com.siulyn.kotolia.core.CaptionRequest
import com.siulyn.kotolia.core.SubtitleVersion
import java.util.UUID

/** Freeze recognition identity before model installation or network preparation can suspend. */
internal class CaptionJob(
    private val start: CaptionStart, version: SubtitleVersion, options: RecognitionOptions,
    cloudEnabled: Boolean, defaultLanguage: String, defaultStyle: String,
    private val overlap: Boolean, private val model: String, private val vad: String,
    translationModel: () -> String, private val backend: String, translationPrompt: () -> String,
) {
    val resumeRun = version.resumeRun(options.fresh)
    val prior = if (resumeRun.isEmpty()) emptyList() else version.recognizedWindows
    val edition = if (options.fresh) UUID.randomUUID().toString() else version.edition
    val language = options.language ?: version.watchLanguage.ifEmpty { defaultLanguage }
    val style = options.style ?: defaultStyle
    val cloud = start.bilingual && cloudEnabled
    val localTranslation = start.bilingual && !cloud
    private val llm = if (localTranslation) translationModel() else ""
    private val prompt = if (localTranslation) translationPrompt() else ""

    fun request(mediaId: String, source: CaptionSource, target: String, context: Int, pipeline: Boolean): CaptionRequest {
        val plan = source.plan
        return CaptionRequest(
            mediaId = mediaId, local = start.local, format = source.format, model = model, vad = vad,
            edition = edition, overlap = overlap, automatic = start.automatic, foreignOnly = start.foreignOnly,
            pipeline = start.cue == null && plan.windows.isNotEmpty() && pipeline,
            language = language, target = target, style = style, localTranslation = localTranslation,
            llm = llm, backend = backend, prompt = prompt, context = context,
            fingerprint = source.fingerprint, windowCount = plan.windows.size,
            fromStream = source.first?.optBoolean("fromStream") == true,
            rangeLength = plan.length, regenerate = start.cue?.selection,
        )
    }
}
