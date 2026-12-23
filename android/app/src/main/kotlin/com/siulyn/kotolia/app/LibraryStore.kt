package com.siulyn.kotolia.app

import com.siulyn.kotolia.core.TaskCoordinator
import com.siulyn.kotolia.core.LibraryTask
import com.siulyn.kotolia.core.AppPreferences
import com.siulyn.kotolia.library.ServerHost
import com.siulyn.kotolia.library.serverError
import com.siulyn.kotolia.library.RemoteMedia
import com.siulyn.kotolia.downloads.PlayerHandoff
import com.siulyn.kotolia.subtitles.CaptionHost
import android.content.SharedPreferences
import com.siulyn.kotolia.core.CoreCommand
import com.siulyn.kotolia.core.Settings
import com.siulyn.kotolia.core.get
import com.siulyn.kotolia.core.SubtitleSnapshot
import com.siulyn.kotolia.core.ModelRecord
import com.siulyn.kotolia.core.LibrarySnapshot
import android.app.Application
import android.net.Uri
import androidx.compose.runtime.*
import androidx.core.content.ContextCompat
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.siulyn.kotolia.R
import com.siulyn.kotolia.cloud.CloudFailure
import com.siulyn.kotolia.cloud.cloudMessage
import com.siulyn.kotolia.core.failureMessage
import com.siulyn.kotolia.cloud.CloudService
import com.siulyn.kotolia.cloud.cloudTransport
import com.siulyn.kotolia.core.CoreClient
import com.siulyn.kotolia.core.SubtitleCommand
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.TranslationBackend
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.downloads.DownloadManager
import com.siulyn.kotolia.downloads.PlaybackDownload
import com.siulyn.kotolia.downloads.prepareStream
import com.siulyn.kotolia.downloads.cleanAbandonedPreviews
import com.siulyn.kotolia.downloads.releasePlaybackDownload
import com.siulyn.kotolia.library.reconcileSeriesArtwork
import com.siulyn.kotolia.library.collectionId
import com.siulyn.kotolia.library.isEpisode
import com.siulyn.kotolia.models.ModelManager
import com.siulyn.kotolia.models.pausedModelPack
import com.siulyn.kotolia.models.reconcileModels
import com.siulyn.kotolia.models.shareTranslationSettings
import com.siulyn.kotolia.models.autoTranslateCurrent
import com.siulyn.kotolia.subtitles.PlaybackClock
import com.siulyn.kotolia.core.MediaRecord
import com.siulyn.kotolia.subtitles.PlaybackCaptions
import com.siulyn.kotolia.subtitles.syncCaptions
import com.siulyn.kotolia.subtitles.CaptionOperation
import com.siulyn.kotolia.subtitles.CaptionTask
import com.siulyn.kotolia.subtitles.SubtitleSession
import java.io.File
import kotlinx.coroutines.*

internal class LibraryStore(override val app: Application) : AndroidViewModel(app), CaptionHost, ServerHost {
    // On Android 12 and earlier the application context doesn't inherit the activity locale.
    override val localizedContext get() = ContextCompat.getContextForLanguage(app)
    override fun message(@androidx.annotation.StringRes id: Int) = localizedContext.getString(id)
    override val root: File = app.filesDir
    override val prefs: SharedPreferences = app.getSharedPreferences("options", 0)
    override val preferences = AppPreferences(prefs)
    override val cloud = CloudService(app.getSharedPreferences("translation_service", 0), cloudTransport(app.packageName))
    override val modelManager = ModelManager(prefs.pausedModelPack())
    override val translationDevices = TranslationBackend.options(app)
    override val translationBackend: String
        get() = prefs[Settings.translationBackend].takeIf { it in translationDevices }
            ?: translationDevices.keys.first()
    override var state by mutableStateOf(LibrarySnapshot())
        private set
    override var webAudio: com.siulyn.kotolia.browser.WebCapture? = null
    override var previousWebRun by mutableStateOf<String?>(null)
    var openingCover by mutableStateOf<com.siulyn.kotolia.library.CoverOrigin?>(null)
    override var selectedMedia by mutableStateOf<MediaRecord?>(null)
        private set
    var copyOffer by mutableStateOf<Uri?>(null)
    override val subtitles = SubtitleSession()
    override var note by mutableStateOf("")
    val tasks = TaskCoordinator()
    override val taskRunning get() = tasks.busy
    override val stopping get() = tasks.stopping
    override var taskLabel: String by tasks::label
    override val downloads = DownloadManager(prefs)
    override val downloadRuntime = PlayerHandoff(this)
    override val captionTask = CaptionTask()
    override val captionActive get() = id.isNotEmpty() && captionTask.media == id && tasks.ownsSelection(id, studioRevision)
    override val playbackCaptions = PlaybackCaptions()
    val autoOffer: List<ModelRecord> get() = playbackCaptions.offer
    val holdSpeed get() = preferences.holdSpeed
    val playbackHistory get() = MediaRecord.history(playableMedia)
    private val playback = PlaybackClock()
    fun recordPlayback(key: String) {
        if (key != id || !playback.recordOnce()) return
        change(CoreCommand.History.played(key))
    }
    private val following get() = captionTask.following

    override fun followPlayback(mediaId: String, playing: Boolean) = playbackCaptions.follow(this, mediaId, playing)

    fun resolveOffer(accept: Boolean) = playbackCaptions.resolve(this, accept)

    override fun beginCaptions(operation: CaptionOperation, follow: Boolean) {
        if (operation.generatesTimeline) subtitles.clearPictures()
        captionTask.begin(id, follow, operation.generatesTimeline)
        playbackCaptions.clearOffer()
        playbackCaptions.afterRecognition(operation.allowsAutoTranslation && autoTranslateCurrent, webLive)
    }

    override val playbackMs get() = playback.position
    override val playbackDuration get() = playback.duration
    override val captionPosition get() = playback.captionPosition(subtitleSnapshot.offsetMs)

    fun playbackPosition(mediaId: String, ms: Long, duration: Long) {
        if (mediaId != id) return
        val seek = playback.sample(ms, duration, android.os.SystemClock.elapsedRealtime())
        if (captionActive) playback.syncCaptions(seek, captionPosition, captionTask.attempt, core, ::launch)
    }
    override var progress: Float by tasks::progress
    var appearance by mutableStateOf(preferences.appearance(message(R.string.legacy_dark), message(R.string.legacy_light)))
    var tab by mutableIntStateOf(1)
    var libraryFolder by mutableStateOf("all")
    internal val remote = com.siulyn.kotolia.library.RemoteShelves(this)
    internal val pages = com.siulyn.kotolia.library.LibraryPages()
    var seriesArtwork by mutableStateOf(emptySet<String>())
    internal var checkedSeriesArtwork = false
    var coverRevision by mutableIntStateOf(0)
    val tabs = com.siulyn.kotolia.browser.BrowserTabs(prefs)
    override val translationPrompt get() = preferences.prompt(state.faithfulPrompt)

    override val id
        get() = selectedMedia?.id.orEmpty()

    private val core = CoreClient(
        app, { key -> media.firstOrNull { it.s("id") == key }?.s("reference").orEmpty() },
        ::message, { target },
    )

    init {
        shareTranslationSettings()
        File(root, "media").mkdirs()
        File(root, "incoming").mkdirs()
        launch {
            cleanAbandonedPreviews()
            reload()
            reconcileModels()
            request(CoreCommand.migrate)
            reload()
        }
    }

    override suspend fun request(op: String, vararg args: Pair<String, Any>) = core.request(op, *args)
    override suspend fun request(command: CoreCommand) = core.request(command.op, *command.args)

    override fun prepareTranslation(mediaId: String, session: String): Pair<String, Long> {
        return playback.follow(session, if (mediaId == id) captionPosition else 0L)
    }

    override fun launch(work: suspend () -> Unit) =
        viewModelScope.launch {
            try {
                work()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                note = when (e) {
                    is CloudFailure -> cloudMessage(e)
                    is com.siulyn.kotolia.library.ServerFailure -> remoteFailure(e)
                    else -> failureMessage(e, ::message)
                }
            }
        }

    override suspend fun reload() {
        val region = android.content.res.Resources.getSystem().configuration.locales[0].country
        state = LibrarySnapshot(request(CoreCommand.state(region == "CN")))
        reconcileSeriesArtwork()
    }

    override fun attachPreview(session: PlaybackDownload) {
        val media = selectedMedia ?: return
        if (media.cacheToken == session.token) selectedMedia = media.withPreview(session.endpoint, session.live)
    }

    override fun finishCacheWait(token: String) {
        selectedMedia?.finishingWait(token)?.let { selectedMedia = it }
    }

    // A failed transfer can outlive its selection. Each resource has its own owner.
    override fun detachPreview(session: PlaybackDownload) {
        if (pendingPlayback == session.token) pendingPlayback = null
        finishCacheWait(session.token)
        selectedMedia?.detachingPreview(session.endpoint, playbackMs)?.let { selectedMedia = it }
    }

    override fun select(source: RowData) {
        pendingPlayback = null
        val next = MediaRecord(source)
        if (next.continuesTimeline(selectedMedia, captionActive)) {
            // Keep the playback clock and subtitle session alive during the handoff.
            selectedMedia = selectedMedia?.forPlayer(playbackMs, next.preview)
            return
        }
        if (id.isNotEmpty() && id != next.id) {
            if (listening || following) cancel()
            releasePlaybackDownload()
        }
        cloud.cancel()
        val item = prepareStream(next)
        playbackCaptions.select(item.row.isEpisode && selectedMedia?.row?.collectionId == item.row.collectionId)
        playback.select(item.position, item.duration)
        previousWebRun = null
        selectedMedia = item
        subtitles.reset()
        loadSubtitleSnapshot()
    }

    override suspend fun remoteTransfer(session: PlaybackDownload, file: File, ext: String) =
        RemoteMedia.transfer(this, session, file, ext)

    override fun remoteFailure(error: Exception) = message(serverError(error))

    override fun close() {
        pendingPlayback = null
        webAudio?.end()
        webAudio = null
        downloads.discardPreview()
        cloud.cancel()
        releasePlaybackDownload()
        playbackCaptions.clearOffer()
        if (listening || following) cancel()
        openingCover = null
        selectedMedia = null
        subtitles.reset()
        launch { reload() }
    }

    override fun applySubtitle(command: SubtitleCommand) = subtitles.update(this, core, command)

    override suspend fun refreshSubtitles(mediaId: String, confirmed: Boolean): SubtitleSnapshot? {
        if (!tasks.ownsSelection(mediaId, studioRevision)) return null
        return subtitles.refresh(this, core, mediaId, confirmed)
    }

    override fun perform(kind: LibraryTask, label: String, translating: Boolean, work: suspend () -> Unit) =
        runLibraryTask(kind, label, translating, work)

    override fun cancel() {
        playbackCaptions.stop()
        stopLibraryTask()
    }

    fun finishCaptions() {
        playback.stopFollowing()
        captionTask.finish()
    }
}
