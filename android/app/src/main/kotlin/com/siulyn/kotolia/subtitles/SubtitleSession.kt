package com.siulyn.kotolia.subtitles

import com.siulyn.kotolia.core.SubtitleSnapshot
import com.siulyn.kotolia.core.SubtitleTrack
import androidx.compose.runtime.*
import com.siulyn.kotolia.R
import com.siulyn.kotolia.core.CoreClient
import com.siulyn.kotolia.core.SubtitleCommand
import com.siulyn.kotolia.core.CoreFailure
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.models.autoTranslateCurrent
import kotlinx.coroutines.*
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/** A confirmed read supersedes a poll. A selection or edit supersedes both. */
internal class SubtitleReads {
    var revision = 0L
        private set
    private var active: Any? = null

    fun invalidate(): Long {
        active = null
        return ++revision
    }

    fun begin(confirmed: Boolean): Any? {
        if (active != null && !confirmed) return null
        return Any().also { active = it }
    }

    fun accepts(token: Any) = active === token
    fun finish(token: Any) { if (accepts(token)) active = null }
}

internal class SubtitleSession {
    private val reads = SubtitleReads()
    private val snapshotLock = Mutex()
    val revision get() = reads.revision
    var snapshot by mutableStateOf(SubtitleSnapshot())
        private set
    var sourceTracks by mutableStateOf(emptyList<SubtitleTrack>())
        private set
    var pictureTrack = ""
        private set
    var pictureCues by mutableStateOf(emptyList<RowData>())
        private set
    var updating by mutableStateOf(false)
        private set

    fun reset() {
        reads.invalidate()
        updating = false
        sourceTracks = emptyList()
        clearPictures()
        snapshot = SubtitleSnapshot()
    }

    fun showPictures(track: String, rows: List<RowData>) {
        pictureTrack = track
        pictureCues = rows
    }

    fun clearPictures() = showPictures("", emptyList())

    suspend fun trySuggestedTracks(expected: Long, tracks: List<SubtitleTrack>, load: suspend (SubtitleTrack) -> Boolean) {
        for (track in tracks.take(8)) {
            if (expected != revision) return
            if (track.forced || track.picture) continue
            try {
                if (load(track)) return
            } catch (e: CancellationException) { throw e }
            catch (_: Exception) { /* Try the next eligible track in the same selection. */ }
        }
    }

    fun chooseTrack(store: CaptionHost, track: SubtitleTrack): Unit = with(store) {
        val item = selectedMedia ?: return
        if (!canEditStudio) return
        val edit = reads.invalidate()
        val generation = subtitleVersion.selectionGeneration
        updating = true
        launch {
            var refresh = false
            try {
                val ok = withTimeout(30000) { useTrack(item, track, edit, generation) }
                if (edit != studioRevision) return@launch
                if (!ok) note = message(R.string.track_unavailable)
                else if (!track.picture) {
                    clearPictures()
                    refresh = true
                }
            } catch (e: Exception) {
                if (edit != studioRevision) return@launch
                if (e is CoreFailure && e.code == "invalid_version") {
                    loadSubtitleSnapshot()
                    throw e
                }
                note = message(R.string.track_unavailable)
            } finally { if (edit == studioRevision) updating = false }
            if (refresh) {
                playbackCaptions.sourceReady(true)
                loadSubtitleSnapshot()
            }
        }
    }

    fun update(store: CaptionHost, core: CoreClient, command: SubtitleCommand): Unit = with(store) {
        val initial = command == SubtitleCommand.Load
        if (!initial && !canEditStudio) {
            note = message(R.string.wait_for_the_current_task_to_finish)
            return
        }
        val mediaId = id
        val revision = reads.invalidate()
        val selection = if (initial || command is SubtitleCommand.Select) emptyArray() else subtitleVersion.selection()
        updating = true
        launch {
            try {
                if (initial && !subtitleSnapshot.isLoaded) {
                    if (revision != studioRevision) return@launch
                    val item = selectedMedia ?: return@launch
                    try {
                        withTimeoutOrNull(18000) {
                            val tracks = discoverTracks(item)
                            if (revision != studioRevision) return@withTimeoutOrNull
                            this@SubtitleSession.sourceTracks = tracks
                            if (!item.hasSubtitleVersions) {
                                trySuggestedTracks(revision, tracks) { useTrack(item, it, revision) }
                            }
                        }
                    } catch (e: CancellationException) { throw e }
                    catch (_: Exception) { /* Keep manual transcription available. */ }
                    if (revision != studioRevision) return@launch
                }
                val updated = snapshot.read(core, command.op, "id" to mediaId, "target" to target, *selection, *command.args)
                if (id != mediaId || revision != studioRevision) return@launch
                if (command == SubtitleCommand.ClearTranslation || command is SubtitleCommand.ClearCue ||
                    command == SubtitleCommand.DeleteTranslation || command == SubtitleCommand.DeleteRun)
                    cloud.pause(subtitleVersion.run, null)
                snapshot = updated
                if (!initial) clearPictures()
                if (!initial) playbackCaptions.stop()
                if (command is SubtitleCommand.Import) {
                    playbackCaptions.sourceReady(autoTranslateCurrent)
                }
            } finally {
                if (revision == studioRevision) updating = false
            }
            if (command is SubtitleCommand.Import) followPlayback(mediaId, false)
        }
    }

    suspend fun refresh(store: CaptionHost, core: CoreClient, mediaId: String, confirmed: Boolean): SubtitleSnapshot? {
        if (mediaId != store.id || mediaId.isEmpty() || updating) return null
        val read = reads.begin(confirmed) ?: return null
        try {
            val updated = snapshotLock.withLock {
                if (!reads.accepts(read) || store.id != mediaId) return null
                snapshot.read(core, "studio", "id" to mediaId, "target" to store.target)
            }
            currentCoroutineContext().ensureActive()
            if (!reads.accepts(read) || store.id != mediaId) return null
            if (updated !== snapshot) {
                snapshot = updated
                if (!confirmed) store.captions.onTimeline?.invoke(updated)
            }
            return updated
        } finally {
            reads.finish(read)
        }
    }
}
