package com.siulyn.kotolia.subtitles

import androidx.compose.runtime.Composable
import androidx.compose.ui.res.stringResource
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.shared.clock

/** What was heard and what was translated of a film that is written window by window. */
internal fun captionLayers(store: LibraryStore): CaptionLayers? {
    val windows = store.captions.coverage?.takeIf { it.durationMs > 0 } ?: return null
    val view = store.studio
    if (store.captions.before.isNotEmpty() && view.s("run") == store.captions.before)
        return CaptionLayers(windows.completedMs, windows.durationMs)
    val cloud = store.captions.cloud
    val counts = cloud != null || view.s("translation").isNotEmpty()
    return CaptionLayers(windows.heardMs(view.list("rows")), windows.durationMs,
        if (counts) cloud?.translated ?: view.optInt("translated") else 0,
        if (counts) cloud?.required ?: view.optInt("required") else 0)
}

/** How far any other running work has come, or null while there is no honest measure. */
internal fun captionFraction(store: LibraryStore): Float? {
    if (store.downloadingPack) return store.packDownload?.fraction?.toFloat()?.coerceIn(0f, 1f)
    val captions = store.captions
    if (captions.sequential) return null
    val status = captions.status
    val cloud = captions.cloud
    val (done, total) = when {
        cloud != null -> cloud.translated.toLong() to cloud.required.toLong()
        status?.s("phase") == "translate" -> status.optLong("translated") to status.optLong("required")
        else -> (status?.optLong("processedMs") ?: 0L) to (status?.optLong("totalMs") ?: 0L)
    }
    return if (total > 0L) (done.toFloat() / total).coerceIn(0f, 1f) else null
}

@Composable
internal fun captionStatus(store: LibraryStore, compact: Boolean = false): String {
    if (store.stopping && store.captionActive) return stringResource(R.string.stopping_task)
    val view = store.studio
    val status = store.captions.status
    val required = view.optInt("required")
    val translated = view.optInt("translated")
    val failure = store.cloud.paused(view, store.target)
    val cloud = store.captions.cloud
    if (!store.captionActive) {
        if (compact) return ""
        if (view.optBoolean("translationPaused")) return stringResource(R.string.translation_paused)
        if (failure != null) return if (failure.failed > 0)
            stringResource(R.string.cloud_failed, failure.failed, failure.pending)
            else stringResource(R.string.cloud_interrupted)
        if (view.optBoolean("watch") && view.optLong("plannedMs") > 0) {
            val coverage = stringResource(R.string.video_coverage, clock(view.optLong("recognizedMs")), clock(view.optLong("plannedMs")))
            return if (required > 0 && view.s("translation").isNotEmpty())
                coverage + "\n" + stringResource(R.string.translated_count, translated, required) else coverage
        }
        return if (required > 0 && view.s("translation").isNotEmpty())
            stringResource(R.string.translated_count, translated, required) else ""
    }
    if (store.downloadingPack) return if (store.packDownload?.verifying == true)
        stringResource(R.string.verifying_model)
    else stringResource(R.string.model_progress, ((store.packDownload?.fraction ?: 0.0) * 100).toInt())
    val phase = status?.s("phase")
    val waiting = if (cloud != null && cloud.retrying > 0)
        " · " + stringResource(R.string.cloud_retrying, cloud.retrying) else ""
    if (cloud != null && (!store.listening || store.captions.sourceComplete))
        return stringResource(R.string.translating_count, cloud.translated, cloud.required) + waiting
    val label = when (phase) {
        "recognize" -> stringResource(R.string.transcribing)
        "speakers" -> stringResource(R.string.marking_speakers)
        "separate" -> stringResource(R.string.separating_speech)
        "translate" -> stringResource(R.string.translating)
        else -> store.busy
    }
    val layers = captionLayers(store)
    if (layers != null) {
        val title = when {
            phase == "speakers" || phase == "separate" -> label
            !layers.listening && layers.translated < layers.required -> return stringResource(R.string.translating) + waiting
            layers.translating -> stringResource(R.string.listening_and_translating)
            else -> stringResource(R.string.transcribing)
        }
        return title + " " + clock(layers.heardMs) + " / " + clock(layers.durationMs) + waiting
    }
    if (cloud != null && !store.captions.sequential) return label
    if (phase == "translate" && !store.captions.sequential) {
        val total = status.optInt("required")
        if (total > 0) return stringResource(R.string.translating_count, status.optInt("translated"), total)
        if (required > 0) return stringResource(R.string.translating_count, translated, required)
    }
    if (phase == "speakers" || phase == "separate") return label
    val processed = status?.optLong("processedMs") ?: 0L
    val total = status?.optLong("totalMs") ?: 0L
    if (store.captions.sequential || total <= 0L)
        return if (processed > 0L) label + "  " + clock(processed) else label
    return label + "  " + clock(processed.coerceAtMost(total)) + " / " + clock(total)
}
