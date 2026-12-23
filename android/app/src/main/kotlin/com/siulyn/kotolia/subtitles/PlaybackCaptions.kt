package com.siulyn.kotolia.subtitles

import com.siulyn.kotolia.core.ModelRecord
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.siulyn.kotolia.core.SuggestedAction
import com.siulyn.kotolia.models.autoTranslateCurrent
import com.siulyn.kotolia.models.automaticResources
import com.siulyn.kotolia.models.missing
import com.siulyn.kotolia.models.preferredStyle
import com.siulyn.kotolia.models.selectedModels

// Delayed player samples at up to 3x are still continuous playback.
internal fun isCaptionSeek(from: Long, to: Long, elapsedMs: Long) =
    to >= 0 && (from - to > 900 || to - from > maxOf(2000L, elapsedMs * 3 + 500))

internal enum class PlaybackAction { Watch, Translate }

internal class PlaybackCaptions {
    private var autoPending = false
    private var offeredThisSession = false
    private var playbackStarted = false
    private var afterSource = false
    var offer by mutableStateOf<List<ModelRecord>>(emptyList())
        private set

    fun select(sameSeries: Boolean) {
        playbackStarted = false
        afterSource = false
        if (!sameSeries) offeredThisSession = false
        autoPending = true
        clearOffer()
    }

    fun clearOffer() { offer = emptyList() }
    fun stop() { autoPending = false }

    fun sourceReady(translate: Boolean) {
        afterSource = true
        autoPending = translate
    }

    fun afterRecognition(translate: Boolean, live: Boolean) {
        afterSource = translate
        autoPending = translate && !live
    }

    fun consume(playing: Boolean, ready: Boolean): Boolean {
        if (playing) playbackStarted = true
        if ((!playbackStarted && !afterSource) || !autoPending || !ready) return false
        autoPending = false
        return true
    }

    // Playback can start before the player, models and selected timeline are all ready.
    fun follow(store: CaptionHost, mediaId: String, playing: Boolean): Unit = with(store) {
        if (selectedMedia?.isWaitingForCache == true || mediaId != id || (playbackDuration <= 0 && !webLive)) return
        if (!consume(playing, canEditStudio && models.isNotEmpty())) return
        val action = playbackTask() ?: return
        if (afterSource && action != PlaybackAction.Translate) return
        val missing = selectedModels(automaticResources(action == PlaybackAction.Watch)).missing
        if (missing.isEmpty()) startPlaybackTask(missing)
        else if (!offeredThisSession) {
            offeredThisSession = true
            offer = missing
        }
    }

    fun resolve(store: CaptionHost, accept: Boolean): Unit = with(store) {
        val missing = offer
        offer = emptyList()
        if (accept && missing.isNotEmpty()) startPlaybackTask(missing)
        else if (!accept && webCaptionSource.isNotEmpty() && (webLive || timeline.rows.isEmpty())) close()
    }

    private fun CaptionHost.playbackTask() = openingTask(
        webLive, webCaptionSource.isNotEmpty(), subtitleVersion.playbackAction,
        subtitleVersion.pendingTranslation && autoTranslateCurrent,
    )

    private fun CaptionHost.startPlaybackTask(missing: List<ModelRecord>) {
        if (taskRunning || selectedMedia == null) return
        val style = subtitleVersion.selectedStyle ?: preferredStyle
        if (webLive) previousWebRun = subtitleVersion.run
        when (playbackTask()) {
            PlaybackAction.Watch -> listen(
                CaptionStart(playbackMs, autoTranslateCurrent, local = selectedMedia?.stream != true, automatic = !webLive),
                missing, RecognitionOptions(style = style),
            )
            PlaybackAction.Translate -> infer(true, language, style, automatic = true)
            null -> Unit
        }
    }
}

// Partial timelines can have text to translate without permission to resume recognition.
internal fun openingTask(webLive: Boolean, webRequest: Boolean, action: SuggestedAction, translate: Boolean): PlaybackAction? = when {
    webLive || (webRequest && action == SuggestedAction.Watch) -> PlaybackAction.Watch
    translate -> PlaybackAction.Translate
    else -> null
}
