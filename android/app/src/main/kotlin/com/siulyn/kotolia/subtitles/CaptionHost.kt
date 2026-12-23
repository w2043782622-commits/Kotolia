package com.siulyn.kotolia.subtitles

import com.siulyn.kotolia.browser.WebCapture
import com.siulyn.kotolia.core.SubtitleCommand
import com.siulyn.kotolia.core.SubtitleSnapshot
import com.siulyn.kotolia.core.SubtitleTrack
import com.siulyn.kotolia.models.ModelHost
import java.util.UUID

/** Recognition and translation workers follow one selection through its session, task and clock. */
internal interface CaptionHost : ModelHost {
    val subtitles: SubtitleSession
    val captionTask: CaptionTask
    val playbackCaptions: PlaybackCaptions
    /** The current task still belongs to the selected video and subtitle revision. */
    val captionActive: Boolean
    val captionPosition: Long
    val translationPrompt: String
    val translationBackend: String
    var previousWebRun: String?
    val webAudio: WebCapture?

    fun beginCaptions(operation: CaptionOperation, follow: Boolean)
    fun prepareTranslation(mediaId: String, session: String = UUID.randomUUID().toString()): Pair<String, Long>
    fun followPlayback(mediaId: String, playing: Boolean)
    fun applySubtitle(command: SubtitleCommand)
    fun loadSubtitleSnapshot() = applySubtitle(SubtitleCommand.Load)
    fun selectSubtitleVersion(run: String, translation: String? = null) =
        applySubtitle(SubtitleCommand.Select(run, translation))
    fun chooseTrack(track: SubtitleTrack) = subtitles.chooseTrack(this, track)
    suspend fun refreshSubtitles(mediaId: String, confirmed: Boolean = false): SubtitleSnapshot?

    override val subtitleSnapshot get() = subtitles.snapshot
    val timeline get() = subtitles.snapshot.timeline
    val studioRevision get() = subtitles.revision
    val studioUpdating get() = subtitles.updating
    val canEditStudio get() = !studioUpdating && !taskRunning && subtitleSnapshot.isLoaded
    val sourceTracks get() = subtitles.sourceTracks
    val pictureCues get() = subtitles.pictureCues
    val pictureTrack get() = subtitles.pictureTrack
    val captions get() = captionTask.progress
    val listening get() = captionTask.listening
    val generating get() = captionTask.generating
    val webLive get() = selectedMedia?.live == true
    val webCaptionSource get() = selectedMedia?.webCaptionSource.orEmpty()
}
