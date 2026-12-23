package com.siulyn.kotolia.subtitles

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.models.autoTranslateCurrent
import com.siulyn.kotolia.models.automaticResources
import com.siulyn.kotolia.models.missing
import com.siulyn.kotolia.models.preferredStyle
import com.siulyn.kotolia.models.selectedModels

// Delayed player samples at up to 3x are still continuous playback.
internal fun isCaptionSeek(from: Long, to: Long, elapsedMs: Long) =
    to >= 0 && (from - to > 900 || to - from > maxOf(2000L, elapsedMs * 3 + 500))

internal fun nextCaptionWindow(pending: List<RowData>, position: Long) =
    pending.indexOfFirst { it.getLong("end") > position }.coerceAtLeast(0)

internal class PlaybackCaptions {
    private var autoPending = false
    private var offeredThisSession = false
    private var playbackStarted = false
    private var afterSource = false
    var offer by mutableStateOf<List<RowData>>(emptyList())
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
    fun follow(store: LibraryStore, mediaId: String, playing: Boolean): Unit = with(store) {
        if (selected?.s("waitingForCache")?.isNotEmpty() == true || mediaId != id || (playbackDuration <= 0 && !webLive)) return
        if (!consume(playing, canEditStudio && models.isNotEmpty())) return
        val action = playbackTask() ?: return
        if (afterSource && action != "translate") return
        val missing = selectedModels(automaticResources(action == "watch")).missing
        if (missing.isEmpty()) startPlaybackTask(missing)
        else if (!offeredThisSession) {
            offeredThisSession = true
            offer = missing
        }
    }

    fun resolve(store: LibraryStore, accept: Boolean): Unit = with(store) {
        val missing = offer
        offer = emptyList()
        if (accept && missing.isNotEmpty()) startPlaybackTask(missing)
        else if (!accept && webCaptionSource.isNotEmpty() && (webLive || timeline.rows.isEmpty())) close()
    }

    private fun LibraryStore.playbackTask() = openingTask(
        webLive, webCaptionSource.isNotEmpty(), studio.s("playbackAction"),
        !studio.optBoolean("watch") && !studio.optBoolean("translationPaused") &&
            studio.optBoolean("needsTranslation") && autoTranslateCurrent,
    )

    private fun LibraryStore.startPlaybackTask(missing: List<RowData>) {
        if (busy.isNotEmpty() || selected == null) return
        val version = studio.list("versions").find { it.s("id") == studio.s("translation") }
        val style = version?.s("prompt_style")?.ifEmpty { null } ?: preferredStyle
        if (webLive) previousWebRun = studio.s("run")
        when (playbackTask()) {
            "watch" -> listen(playbackMs, autoTranslateCurrent, missing,
                selected?.s("kind") != "online_stream", automatic = !webLive, foreignOnly = true, style = style)
            "translate" -> infer(true, language, style, automatic = true)
        }
    }
}

// Partial timelines can have text to translate without permission to resume recognition.
internal fun openingTask(webLive: Boolean, webRequest: Boolean, action: String, translate: Boolean): String? = when {
    webLive || (webRequest && action == "watch") -> "watch"
    translate -> "translate"
    else -> null
}
