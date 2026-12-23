package com.siulyn.kotolia.app

import android.app.Application
import android.net.Uri
import androidx.compose.runtime.*
import androidx.core.content.ContextCompat
import androidx.core.content.edit
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.siulyn.kotolia.R
import com.siulyn.kotolia.cloud.CloudFailure
import com.siulyn.kotolia.cloud.cloudMessage
import com.siulyn.kotolia.core.failureMessage
import com.siulyn.kotolia.cloud.CloudService
import com.siulyn.kotolia.cloud.cloudTransport
import com.siulyn.kotolia.core.CoreClient
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.TranslationBackend
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.localizedCoreMessage
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.diagnostics.Diagnostics
import com.siulyn.kotolia.downloads.PlaybackDownload
import com.siulyn.kotolia.downloads.VideoRequests
import com.siulyn.kotolia.downloads.prepareStream
import com.siulyn.kotolia.downloads.discardStreamFiles
import com.siulyn.kotolia.downloads.releasePlaybackDownload
import com.siulyn.kotolia.library.reconcileSeriesArtwork
import com.siulyn.kotolia.library.collectionId
import com.siulyn.kotolia.library.isEpisode
import com.siulyn.kotolia.models.PackDownload
import com.siulyn.kotolia.models.reconcileModels
import com.siulyn.kotolia.models.shareTranslationSettings
import com.siulyn.kotolia.models.autoTranslateCurrent
import com.siulyn.kotolia.shared.parsePlaybackSpeed
import com.siulyn.kotolia.subtitles.isCaptionSeek
import com.siulyn.kotolia.subtitles.PlaybackCaptions
import com.siulyn.kotolia.subtitles.pollCaptionTask
import com.siulyn.kotolia.subtitles.CaptionProgress
import com.siulyn.kotolia.subtitles.SubtitleSnapshot
import com.siulyn.kotolia.subtitles.editSelection
import com.siulyn.kotolia.subtitles.discoverTracks
import com.siulyn.kotolia.subtitles.useTrack
import java.io.File
import java.util.UUID
import kotlinx.coroutines.*
import kotlinx.coroutines.sync.withLock
import org.json.JSONObject

internal class LibraryStore(val app: Application) : AndroidViewModel(app) {
    // On Android 12 and earlier the application context doesn't inherit the activity locale.
    val localizedContext get() = ContextCompat.getContextForLanguage(app)
    fun message(@androidx.annotation.StringRes id: Int) = localizedContext.getString(id)
    fun coreLabel(raw: String) = localizedCoreMessage(raw, ::message)
    val root = app.filesDir
    val prefs = app.getSharedPreferences("options", 0)
    val cloud = CloudService(app.getSharedPreferences("translation_service", 0), cloudTransport(app.packageName))
    var packDownload by mutableStateOf(prefs.getString("pausedPack", null)?.let {
        PackDownload(it, prefs.getLong("packTotal", 0), prefs.getLong("packBytes", 0), paused = true)
    })
    val downloadingPack get() = packDownload?.paused == false
    val translationDevices = TranslationBackend.options(app)
    val translationBackend: String
        get() = prefs.getString(TranslationBackend.key, null)?.takeIf { it in translationDevices }
            ?: translationDevices.keys.first()
    var state by mutableStateOf(JSONObject())
    var webAudio: com.siulyn.kotolia.browser.WebCapture? = null
    val webLive get() = selected?.optBoolean("webLive") == true
    var previousWebRun by mutableStateOf<String?>(null)
    val webCaptionSource get() = selected?.s("webCaptionSource").orEmpty()
    var openingCover by mutableStateOf<com.siulyn.kotolia.library.CoverOrigin?>(null)
    var selected by mutableStateOf<RowData?>(null)
    var copyOffer by mutableStateOf<Uri?>(null)
    private var subtitleView by mutableStateOf(SubtitleSnapshot())
    val studio get() = subtitleView.view
    val timeline get() = subtitleView.timeline
    var note by mutableStateOf("")
    var busy by mutableStateOf("")
    var stopping by mutableStateOf(false)
        private set
    val playbackTraffic = com.siulyn.kotolia.downloads.PlaybackTraffic()
    var streamCache by mutableStateOf<PlaybackDownload?>(null)
    val transfers = mutableStateListOf<PlaybackDownload>()
    @Volatile var pendingPlayback: String? = null
    val saving get() = transfers.firstOrNull { it.source == selected?.s("url") || (id.isNotEmpty() && it.mediaId == id) }
    val downloadPercent get() = saving?.percent ?: 0
    var videoLimit by mutableIntStateOf(prefs.getInt("videoLimit", 3).coerceIn(1, 6))
    var segmentLimit by mutableIntStateOf(prefs.getInt("segmentLimit", 6).coerceIn(1, 16))
    var globalRequestLimit by mutableIntStateOf(VideoRequests.valid(prefs.getInt("globalRequestLimit", VideoRequests.DEFAULT)))
        private set

    init { VideoRequests.shared.resize(globalRequestLimit) }

    fun changeRequestLimit(limit: Int) {
        globalRequestLimit = VideoRequests.valid(limit)
        VideoRequests.shared.resize(globalRequestLimit)
        prefs.edit().putInt("globalRequestLimit", globalRequestLimit).apply()
    }

    val canDownload get() = transfers.count { !it.completed && !it.queued } < videoLimit
    private var inferring by mutableStateOf(false)
    val captions = CaptionProgress()
    val captionActive get() = busy.isNotEmpty() && translationMedia == id && id.isNotEmpty()
    private var studioRevision = 0L
    private val snapshotLock = kotlinx.coroutines.sync.Mutex()
    private var activeRead: Any? = null
    var sourceTracks by mutableStateOf(emptyList<RowData>())
    var pictureCues by mutableStateOf(emptyList<RowData>())
    /** The track that is being drawn while [pictureCues] has any. */
    var pictureTrack = ""
    var studioUpdating by mutableStateOf(false)
        private set
    val canEditStudio get() = !studioUpdating && busy.isEmpty() && studio.has("rows")
    private val playbackCaptions = PlaybackCaptions()
    val autoOffer get() = playbackCaptions.offer
    val holdSpeed get() = prefs.getString("holdSpeed", null)?.let(::parsePlaybackSpeed) ?: 3f
    val playableMedia get() = media + state.list("streams")
    val playbackHistory get() = playableMedia.filter { it.optLong("playedOrder") > 0 }
        .sortedByDescending { it.optLong("playedOrder") }
    private var recorded = false
    fun recordPlayback(key: String) {
        if (recorded || key != id) return
        recorded = true
        change("played", "id" to key)
    }
    var generating by mutableStateOf(false)
        private set

    val autoTranslate get() = prefs.getBoolean("autoTranslate", true)
    private var following = false

    fun followPlayback(mediaId: String, playing: Boolean) = playbackCaptions.follow(this, mediaId, playing)

    fun resolveOffer(accept: Boolean) = playbackCaptions.resolve(this, accept)

    fun beginCaptions(bilingual: Boolean, follow: Boolean, generate: Boolean = false) {
        if (generate) pictureCues = emptyList()
        generating = generate
        playbackCaptions.clearOffer()
        captions.reset()
        translationMedia = id
        playbackCaptions.afterRecognition(!bilingual && autoTranslateCurrent, webLive)
        following = follow
    }

    var playbackMs = 0L
        private set
    var playbackDuration = 0L
        private set
    var onWindowSeek: ((Long) -> Unit)? = null
    var onWindowReady: ((Long) -> Unit)? = null
    private var translationSession = ""
    private var translationMedia by mutableStateOf("")
    private var lastSample: Long? = null
    val captionPosition get() = (playbackMs - studio.optLong("offset")).coerceAtLeast(0L)
    private var lastPriority = 0L
    private var priorityRevision = 0L

    fun playbackPosition(mediaId: String, ms: Long, duration: Long) {
        if (mediaId != id) return
        playbackDuration = duration
        val now = android.os.SystemClock.elapsedRealtime()
        val seek = isCaptionSeek(playbackMs, ms, now - (lastSample ?: now))
        lastSample = now
        playbackMs = ms.coerceAtLeast(0L)
        val position = captionPosition
        if (seek) onWindowSeek?.invoke(position)
        if (mediaId != translationMedia || translationSession.isEmpty()) return
        if (!seek && position >= lastPriority && position - lastPriority < 250) return
        lastPriority = position
        val session = translationSession
        val revision = ++priorityRevision
        launch {
            request("translationPosition", "session" to session, "position" to position, "revision" to revision)
        }
    }
    var listening by mutableStateOf(false)
    var progress by mutableFloatStateOf(0f)
    // Migrate the original display labels once. New preferences never depend on the UI language.
    var appearance by mutableStateOf(when (val saved = prefs.getString("theme", "system")) {
        message(R.string.legacy_dark) -> "dark"
        message(R.string.legacy_light) -> "light"
        "dark", "light" -> saved
        else -> "system"
    }.also { if (it != prefs.getString("theme", "system")) prefs.edit().putString("theme", it).apply() })
    var tab by mutableIntStateOf(1)
    var libraryFolder by mutableStateOf("all")
    internal val remote = com.siulyn.kotolia.library.RemoteShelves(this)
    internal val pages = com.siulyn.kotolia.library.LibraryPages()
    var seriesArtwork by mutableStateOf(emptySet<String>())
    internal var checkedSeriesArtwork = false
    var coverRevision by mutableIntStateOf(0)
    val tabs = com.siulyn.kotolia.browser.BrowserTabs(prefs)
    private var task: Job? = null
    val target
        get() = prefs.getString("target", "zh-CN")!!

    val translationPrompt: String
        get() = if (prefs.getBoolean("promptEnabled", false))
            prefs.getString("translationPrompt", state.s("faithfulPrompt")).orEmpty().trim()
        else ""

    val language
        get() = prefs.getString("language", "auto")!!

    val models
        get() = state.list("models")

    val media
        get() = state.list("media")

    val id
        get() = selected?.s("id").orEmpty()

    private val core = CoreClient(
        app, { key -> media.firstOrNull { it.s("id") == key }?.s("reference").orEmpty() },
        ::message,
    )

    init {
        shareTranslationSettings()
        File(root, "media").mkdirs()
        File(root, "incoming").mkdirs()
        launch {
            prefs.getString("transientPreview", null)?.let { key ->
                discardStreamFiles(key)
                if (prefs.getString("transientPreview", null) == key)
                    prefs.edit().remove("transientPreview").apply()
            }
            // A terminated player can leave its completed HLS cache behind.
            val old = prefs.getString("finishedPreview", null)
            if (old != null && runCatching { UUID.fromString(old).toString() }.getOrNull() == old) {
                withContext(Dispatchers.IO) { File(root, "incoming/$old.parts").deleteRecursively() }
                prefs.edit().remove("finishedPreview").apply()
            }
            reload()
            reconcileModels()
            request("migrate")
            reload()
        }
    }

    suspend fun request(op: String, vararg args: Pair<String, Any>) = core.request(op, *args)

    fun markInference(mediaId: String) {
        translationMedia = mediaId
        inferring = true
    }

    fun prepareTranslation(mediaId: String, session: String = UUID.randomUUID().toString()): Pair<String, Long> {
        translationMedia = mediaId
        translationSession = session
        lastPriority = if (mediaId == id) (playbackMs - studio.optLong("offset")).coerceAtLeast(0L) else 0L
        return translationSession to lastPriority
    }

    fun launch(work: suspend () -> Unit) =
        viewModelScope.launch {
            try {
                work()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                note = when (e) {
                    is CloudFailure -> cloudMessage(e)
                    is com.siulyn.kotolia.library.ServerFailure -> message(com.siulyn.kotolia.library.serverError(e))
                    else -> failureMessage(e, ::message)
                }
            }
        }

    suspend fun reload() {
        val region = android.content.res.Resources.getSystem().configuration.locales[0].country
        state = request("state", "preferCN" to (region == "CN"))
        reconcileSeriesArtwork()
    }

    fun change(op: String, vararg args: Pair<String, Any>) = launch {
        request(op, *args)
        reload()
    }

    fun select(source: RowData) {
        pendingPlayback = null
        // Hand the same timeline to the native player without resetting the clock or subtitles.
        if (id.isNotEmpty() && id == source.s("id") && !webLive && !source.optBoolean("webLive") &&
            source.s("webCaptionSource").isEmpty() && selected?.optBoolean("browserMedia") != true &&
            (webCaptionSource.isNotEmpty() || selected?.s("kind") == "online_stream" || captionActive)) {
            selected = JSONObject(selected.toString()).put("position", playbackMs).apply {
                remove("webCaptionSource")
                if (source.s("preview").isNotEmpty()) {
                    put("preview", source.s("preview"))
                    remove("waitingForCache")
                }
            }
            return
        }
        if (id.isNotEmpty() && id != source.s("id")) {
            if (listening || following) cancel()
            releasePlaybackDownload()
        }
        cloud.cancel()
        val item = prepareStream(source)
        playbackCaptions.select(item.isEpisode && selected?.collectionId == item.collectionId)
        recorded = false
        lastSample = null
        playbackMs = item.optLong("position")
        playbackDuration = item.optLong("duration")
        sourceTracks = emptyList()
        pictureCues = emptyList()
        previousWebRun = null
        selected = item
        subtitleView = SubtitleSnapshot()
        studioAction("studio")
    }

    fun close() {
        pendingPlayback = null
        webAudio?.end()
        webAudio = null
        streamCache?.worker?.cancel()
        streamCache = null
        cloud.cancel()
        releasePlaybackDownload()
        studioRevision++
        studioUpdating = false
        playbackCaptions.clearOffer()
        if (listening || following) cancel()
        openingCover = null
        selected = null
        sourceTracks = emptyList()
        pictureCues = emptyList()
        subtitleView = SubtitleSnapshot()
        launch { reload() }
    }

    fun chooseTrack(track: RowData) {
        val item = selected ?: return
        if (!canEditStudio) return
        studioUpdating = true
        launch {
            var refresh = false
            try {
                val ok = withTimeout(30000) { useTrack(item, track, true) }
                if (item !== selected) return@launch
                if (!ok) note = message(R.string.track_unavailable)
                else if (track.optInt("picture") == 0) {
                    pictureCues = emptyList()
                    refresh = true
                }
            } catch (e: Exception) {
                if (item === selected) note = message(R.string.track_unavailable)
            } finally { if (item === selected) studioUpdating = false }
            if (refresh) {
                playbackCaptions.sourceReady(true)
                studioAction("studio")
            }
        }
    }

    fun studioAction(op: String, vararg args: Pair<String, Any>) {
        val initial = op == "studio" && args.isEmpty()
        if (!initial && !canEditStudio) {
            note = message(R.string.wait_for_the_current_task_to_finish)
            return
        }
        val mediaId = id
        val revision = ++studioRevision
        val selection = if (op == "studio") emptyArray() else studio.editSelection()
        studioUpdating = true
        launch {
            try {
                if (initial && !studio.has("rows")) {
                    val item = selected ?: return@launch
                    try {
                        withTimeoutOrNull(18000) {
                            val tracks = discoverTracks(item)
                            if (revision != studioRevision) return@withTimeoutOrNull
                            sourceTracks = tracks
                            if (item.optInt("tracks") == 0) {
                                for (track in tracks.take(8)) {
                                    if (track.optInt("forced") == 1 || track.optInt("picture") == 1) continue
                                    try {
                                        if (useTrack(item, track, false)) break
                                    } catch (e: CancellationException) { throw e }
                                    catch (_: Exception) { /* Try the next eligible track. */ }
                                }
                            }
                        }
                    } catch (e: CancellationException) { throw e }
                    catch (_: Exception) { /* Keep manual transcription available. */ }
                    if (revision != studioRevision) return@launch
                }
                val updated = subtitleView.read(core, op, "id" to mediaId, "target" to target, *selection, *args)
                if (id != mediaId || revision != studioRevision) return@launch
                if (op in setOf("clearTranslation", "clearCueTranslation", "deleteTranslation", "deleteRun"))
                    cloud.pause(studio.s("run"), null)
                subtitleView = updated
                if (!initial) pictureCues = emptyList()
                if (!initial) playbackCaptions.stop()
                if (op == "import") {
                    playbackCaptions.sourceReady(autoTranslateCurrent)
                }
            } finally {
                if (revision == studioRevision) studioUpdating = false
            }
            if (op == "import") followPlayback(mediaId, false)
        }
    }

    /** A completed window or final read supersedes any older status poll. */
    suspend fun refreshSubtitles(mediaId: String, confirmed: Boolean = false): RowData? {
        if (mediaId != id || mediaId.isEmpty() || studioUpdating || (!confirmed && activeRead != null)) return null
        val revision = studioRevision
        val read = Any()
        activeRead = read
        try {
            val updated = snapshotLock.withLock {
                if (read !== activeRead || revision != studioRevision || id != mediaId) return null
                subtitleView.read(core, "studio", "id" to mediaId, "target" to target)
            }
            currentCoroutineContext().ensureActive()
            if (read !== activeRead || revision != studioRevision || id != mediaId) return null
            if (updated !== subtitleView) {
                subtitleView = updated
                if (!confirmed) captions.onTimeline?.invoke(updated.view)
            }
            return updated.view
        } finally {
            if (activeRead === read) activeRead = null
        }
    }

    fun perform(label: String, translating: Boolean = false, work: suspend () -> Unit) {
        if (busy.isNotEmpty()) {
            note = message(R.string.wait_for_the_current_task_to_finish)
            return
        }
        busy = label
        progress = 0f
        val taskMedia = id
        val initialRevision = studioRevision
        task = launch {
            Diagnostics.event("task.started")
            val status = launch { pollCaptionTask(translating) { inferring } }
            try {
                work()
                Diagnostics.event("task.completed")
            } catch (e: Exception) {
                // The core reports a stop as a failed call. Whoever stopped it needs no notice about that.
                val stopped = stopping || e is CancellationException
                Diagnostics.event(if (stopped) "task.cancelled" else "task.failed")
                throw if (stopped && e !is CancellationException) CancellationException("Stopped") else e
            } finally {
                inferring = false
                translationSession = ""
                translationMedia = ""
                captions.reset()
                status.cancel()
                generating = false
                following = false
                try {
                    withContext(NonCancellable) {
                        reload()
                        if (id == taskMedia && initialRevision == studioRevision)
                            refreshSubtitles(taskMedia, confirmed = true)
                    }
                } finally {
                    stopping = false
                    busy = ""
                }
            }
        }
    }

    fun cancel() {
        playbackCaptions.stop()
        if (stopping) return
        val current = task?.takeIf { it.isActive } ?: return
        stopping = true
        cloud.cancel()
        launch {
            if (current == task && current.isActive) {
                try {
                    request("cancel")
                } finally {
                    current.cancel()
                }
            }
        }
    }
}
