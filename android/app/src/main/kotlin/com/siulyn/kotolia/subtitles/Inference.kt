package com.siulyn.kotolia.subtitles

import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.cloud.translateCloud
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.models.translationContext
import com.siulyn.kotolia.models.autoTranslateCurrent
import com.siulyn.kotolia.models.captionSplit
import com.siulyn.kotolia.models.installMissingModels
import com.siulyn.kotolia.models.modelId
import com.siulyn.kotolia.models.missing
import com.siulyn.kotolia.models.preferredStyle
import com.siulyn.kotolia.models.playbackRequirements
import com.siulyn.kotolia.models.requirements
import com.siulyn.kotolia.models.selectedModels

internal val LibraryStore.supportsCaptionPipeline: Boolean
    get() = Runtime.getRuntime().availableProcessors() >= 4 &&
        app.getSystemService(android.app.ActivityManager::class.java)?.isLowRamDevice == false

internal fun LibraryStore.infer(
    translate: Boolean,
    language: String = this.language, style: String = preferredStyle,
    automatic: Boolean = false, intent: TranslationIntent = TranslationIntent(),
    split: Boolean = captionSplit(translate && !automatic && intent.foreignOnly),
) {
    if (!canEditStudio) return
    val local = selected?.s("kind") != "online_stream"
    val windowed = local && playbackDuration in 1..86400000L && autoTranslateCurrent
    val resources = translationResources(intent, split)
    val resume = translate && !automatic && resources.needsOriginal
    if ((!translate && windowed) || resume) {
        val bilingual = translate || autoTranslateCurrent
        val missing = if (resume) selectedModels(resources).missing else playbackRequirements(split) +
            if (bilingual) requirements(true, false) else emptyList()
        listen(playbackMs, bilingual, missing,
            local, automatic = automatic, foreignOnly = true,
            inputLanguage = if (translate) studio.s("watchLanguage").ifEmpty { this.language } else language,
            style = style, split = split, fresh = !translate && studio.s("run").isNotEmpty())
        return
    }
    if (translate && cloud.enabled) {
        translateCloud(style, automatic, intent)
        return
    }
    beginCaptions(translate, automatic, generate = !translate)
    val seed = studio.s("translation")
    val outputLanguage = target
    val mediaId = id
    val run = studio.s("run")
    val missing = requirements(translate, split, split)
    val chosen = modelId(if (translate) "translation" else "asr")
    val vad = modelId("vad")
    val prompt = if (translate) intent.instructions.trim().ifEmpty { translationPrompt } else ""
    val backend = translationBackend
    perform(message(R.string.preparing_subtitles), translating = translate) {
        installMissingModels(missing)
        markInference(mediaId)
        busy = if (translate) message(R.string.translating) else message(R.string.transcribing)
        progress = 0f
        if (translate) {
            val (translationSession, lastPriority) = prepareTranslation(mediaId)
            val result = request(
                "translate",
                "session" to translationSession,
                "position" to lastPriority,
                "contextLines" to translationContext,
                "id" to mediaId,
                "model" to chosen,
                "run" to run,
                "seed" to seed,
                "translation" to seed,
                *intent.parameters(),
                "style" to style,
                "translationBackend" to backend,
                "translationPrompt" to prompt,
                "target" to outputLanguage,
            )
            if (mediaId == id && result.optBoolean("unchanged")) note = message(R.string.translation_unchanged)
        } else
            request(
                "asr", "edition" to java.util.UUID.randomUUID().toString(),
                "id" to mediaId,
                "model" to chosen,
                "vad" to vad,
                "overlapOnly" to split,
                "pipeline" to (split && supportsCaptionPipeline),
                "language" to language,
                "target" to outputLanguage,
            )
    }
}
