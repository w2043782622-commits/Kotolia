package com.siulyn.kotolia.subtitles

import com.siulyn.kotolia.R
import com.siulyn.kotolia.core.LibraryTask
import com.siulyn.kotolia.core.*
import com.siulyn.kotolia.models.captionSplit
import com.siulyn.kotolia.models.installMissingModels
import com.siulyn.kotolia.models.modelId
import com.siulyn.kotolia.models.preferredStyle
import com.siulyn.kotolia.models.translationContext

internal fun CaptionHost.listen(
    start: CaptionStart, missing: List<ModelRecord>, options: RecognitionOptions = RecognitionOptions(),
) {
    if (!canEditStudio) return
    val media = selectedMedia ?: return
    val local = start.local
    val automatic = start.automatic
    val cue = start.cue
    val split = options.split ?: captionSplit(!options.fresh)
    val job = CaptionJob(
        start, subtitleVersion, options, cloud.enabled, language, preferredStyle,
        overlap = split && playbackDuration > 0, model = modelId("asr"), vad = modelId("vad"),
        translationModel = { modelId("translation") },
        backend = translationBackend, translationPrompt = { translationPrompt },
    )
    beginCaptions(start.operation, follow = true)
    val mediaId = media.id
    val capture = webAudio?.takeIf { media.browserMedia && webLive }
    perform(LibraryTask.Watch, message(R.string.preparing_subtitles), translating = job.localTranslation) {
        installMissingModels(missing)
        if (id != mediaId) return@perform
        val input = PlaybackInput(this)
        val source = CaptionSource(input, media, local, start.position, capture)
        try {
            source.prepare(job.resumeRun)
            if (id != mediaId || (automatic && !source.supportsAutomatic)) return@perform
            captionTask.listen()
            taskLabel = if (local) message(R.string.transcribing) else message(R.string.transcribing_online_audio)
            progress = 0f
            val plan = source.plan
            captions.sequential = source.live || plan.windows.isEmpty()
            val config = job.request(mediaId, source, target, translationContext, supportsCaptionPipeline)
            val worker = CaptionWorker(input, source, config)
            if (cue != null) {
                val window = cue.window(plan.windows.map { it.row })
                if (source.live || window == null) throw UserFailure(message(R.string.regenerate_unavailable))
                captions.sequential = true
                val result = worker.process(window)
                if (job.cloud) translateRegenerated(mediaId, job.style, result.row)
                return@perform
            }
            followCloud(job.cloud, mediaId, job.style, automatic) { publish ->
                if (plan.windows.isEmpty()) {
                    worker.process(source.first)
                    publish()
                } else {
                    captions.before = if (job.prior.isEmpty()) subtitleVersion.run else ""
                    worker.generate(plan.recognized(job.prior)) {
                        if (job.cloud) publish() else refreshSubtitles(mediaId, confirmed = true)
                    }
                }
            }
            if (refreshSubtitles(mediaId, confirmed = true)?.heardNothing == true)
                note = message(R.string.core_no_speech_detected)
        } finally {
            source.close()
        }
    }
}
