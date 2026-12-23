package com.siulyn.kotolia.downloads

import com.siulyn.kotolia.core.CoreCommand
import com.siulyn.kotolia.core.Settings
import com.siulyn.kotolia.core.get
import com.siulyn.kotolia.core.set
import com.siulyn.kotolia.core.remove
import androidx.core.content.edit
import com.siulyn.kotolia.R
import com.siulyn.kotolia.core.UserFailure
import com.siulyn.kotolia.core.checkForUser
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.diagnostics.Diagnostics
import com.siulyn.kotolia.core.MediaRecord
import java.io.File
import java.net.URL
import java.util.UUID
import kotlinx.coroutines.*

internal suspend fun DownloadHost.cleanAbandonedPreviews() {
    prefs[Settings.transientPreview]?.let { key ->
        discardStreamFiles(key)
        if (prefs[Settings.transientPreview] == key)
            prefs.edit { remove(Settings.transientPreview) }
    }
    // A terminated player can leave its completed HLS cache behind.
    val old = prefs[Settings.finishedPreview]
    if (old != null && runCatching { UUID.fromString(old).toString() }.getOrNull() == old) {
        withContext(Dispatchers.IO) { File(root, "incoming/$old.parts").deleteRecursively() }
        if (prefs[Settings.finishedPreview] == old)
            prefs.edit { remove(Settings.finishedPreview) }
    }
}

internal fun DownloadHost.prepareStream(next: MediaRecord): MediaRecord {
    val source = next.url
    if (streamCache?.source != source || !next.supportsPreview) downloads.discardPreview()
    if (!next.supportsPreview) return next
    val ext = downloadableExtension(source) ?: return next
    val shared = (transfers + listOfNotNull(streamCache)).firstOrNull { (it.source == source || (it.mediaId.isNotEmpty() && it.mediaId == next.id)) && it.occupiesSlot }
    if (shared != null) {
        if (shared.mediaId.isEmpty()) shared.mediaId = next.id
        if (shared.endpoint.isNotEmpty()) return next.withPreview(shared.endpoint, shared.live)
        if (!shared.plainTransfer && !shared.finalizing) return next.waitingFor(shared.token)
        return next
    }
    if (!source.startsWith("nas://") && state.downloads.any { it.url == source }) return next
    val key = UUID.randomUUID().toString()
    val session = PlaybackDownload(source, next.title, next.position, key)
    session.preparePreview()
    session.mediaId = next.id
    downloads.preview = session
    prefs.edit { this[Settings.transientPreview] = key }
    runTransfer(session, ext)
    return next.waitingFor(session.token)
}

private suspend fun DownloadHost.discardFailedPreview(session: PlaybackDownload, error: Exception) {
    val source = session.source
    val key = session.key
    if (source.startsWith("nas://") && streamCache === session && error !is CancellationException) {
        if (selectedMedia?.url == source) close()
        note = remoteFailure(error)
    }
    if (streamCache === session) downloads.preview = null
    discardStreamFiles(key)
    if (prefs[Settings.transientPreview] == key)
        prefs.edit { remove(Settings.transientPreview) }
}

private suspend fun DownloadHost.discardStreamFiles(key: String) = withContext(Dispatchers.IO) {
    if (runCatching { UUID.fromString(key).toString() }.getOrNull() == key) {
        val dir = File(root, "incoming")
        for (suffix in listOf("", ".block", ".ranges", ".resume", ".m3u8", ".m3u8.resume"))
            File(dir, key + suffix).delete()
        File(dir, "$key.parts").deleteRecursively()
        File(dir, "$key.blocks").deleteRecursively()
    }
}

internal fun DownloadHost.releasePlaybackDownload(completed: PlaybackDownload? = saving) {
    val session = completed ?: return
    if (!session.completed || !downloads.queue.remove(session)) return
    launch {
        request("previewClose", "token" to session.token)
        withContext(Dispatchers.IO) { File(root, "incoming/${session.key}.parts").deleteRecursively() }
        if (prefs[Settings.finishedPreview] == session.key)
            prefs.edit { remove(Settings.finishedPreview) }
    }
}

internal fun downloadableExtension(source: String): String? =
    if (source.startsWith("nas://")) source.substringAfterLast('.').takeIf {
        it in setOf("mp4", "m4v", "mov", "mkv", "webm")
    } else runCatching { URL(source) }.getOrNull()?.takeIf {
        it.protocol in setOf("https", "http") && it.userInfo == null && it.host.isNotEmpty()
    }?.path?.substringAfterLast('.', "")?.lowercase()?.takeIf {
        it in setOf("m3u8", "mp4", "m4v", "mov", "mkv", "webm")
    }

internal fun DownloadHost.downloadVideo(
    source: String, title: String, position: Long = 0, key: String = UUID.randomUUID().toString(), play: Boolean = false,
    streamId: String = "",
) {
    downloads.queue.matching(source, streamId, key)?.let { active ->
        if (active.queued) note = message(R.string.download_queued)
        else if (play) active.requestPlay(downloadRuntime, position)
        else note = message(R.string.another_video_is_downloading)
        return
    }
    val ext = downloadableExtension(source)
    if (ext == null) {
        note = message(R.string.stream_only)
        return
    }
    media.find { it.s("kind") == "downloaded" && it.s("url") == source }?.let {
        if (play) select(it) else note = message(R.string.video_already_downloaded)
        return
    }
    // Resume a paused NAS task with its checkpoint instead of promoting
    // an independent playback cache into a second download.
    val existing = state.downloads.find { it.url == source }
    streamCache?.takeIf { canDownload && (it.source == source || (streamId.isNotEmpty() && it.mediaId == streamId)) && (existing == null || it.key == existing.id) }?.let { stream ->
        if (stream.live) {
            note = message(R.string.stream_only)
            return
        }
        downloads.promote(stream)
        if (!play) note = message(R.string.added_to_downloads)
        else stream.requestPlay(downloadRuntime, position)
        return
    }
    val session = PlaybackDownload(source, title, position, existing?.id ?: key)
    session.mediaId = streamId
    if (runCatching { UUID.fromString(session.key).toString() }.getOrNull() != session.key) return
    if (!canDownload) session.enqueue()
    if (session.queued) {
        session.bytes = existing?.bytes ?: 0
        session.total = existing?.total ?: 0
        session.segments = existing?.segments ?: 0
        session.count = existing?.count ?: 0
        note = message(R.string.download_queued)
    } else if (!play) note = message(R.string.added_to_downloads)
    downloads.queue.add(session)
    if (play && !session.queued) session.requestPlay(downloadRuntime, position)
    runTransfer(session, ext)
}

private fun DownloadHost.runTransfer(session: PlaybackDownload, ext: String) {
    val source = session.source
    val title = session.title
    session.worker = launch {
        val key = session.key
        var meter: Job? = null
        val hls = ext == "m3u8"
        val path = "media/$key." + if (hls) "mp4" else ext
        val file = File(root, "incoming/$key")
        suspend fun status(value: String) {
            request("task","id" to key,"url" to source,"title" to title,
                "kind" to if (hls) "hls" else "direct", "status" to value,
                "bytes" to session.bytes, "total" to session.total,
                "segments" to session.segments, "count" to session.count)
        }
        suspend fun register() {
            Diagnostics.event("download.started")
            status("downloading")
            if (prefs[Settings.transientPreview] == key)
                prefs.edit { remove(Settings.transientPreview) }
            reload()
        }
        try {
            if (session.queued) {
                status("queued")
                reload()
                session.admission.await()
                currentCoroutineContext().ensureActive()
            }
            meter = CoroutineScope(currentCoroutineContext()).launch { session.measure() }
            if (session.onDemand) session.registerSave = { register() } else register()
            when {
                source.startsWith("nas://") -> remoteTransfer(session, file, ext)
                hls -> downloadHls(source, file, session)
                else -> session.direct(downloadRuntime, file, ext)
            }
            currentCoroutineContext().ensureActive()
            session.beginFinalization()
            withContext(NonCancellable) {
                checkForUser(file.renameTo(File(root,path))) { message(R.string.unable_to_save_video) }
                val saved = request(CoreCommand.addDownload(source, title, path, session.mediaId))
                status("completed")
                Diagnostics.event("download.completed")
                session.complete()
                session.mediaId = saved.s("id")
                if (session.endpoint.isEmpty() || selectedMedia?.preview != session.endpoint) releasePlaybackDownload(session)
                else if (hls) prefs.edit { this[Settings.finishedPreview] = key }
                note = message(R.string.saved_to_library)
            }
        } catch (e: Exception) {
            withContext(NonCancellable) {
                detachPreview(session)
                runCatching { request("previewClose","token" to session.token) }
                if (session.streaming) {
                    discardFailedPreview(session, e)
                    return@withContext
                }
                if (!hls && !File(file.path + ".resume").exists() && !File(file.path + ".ranges").exists()) {
                    file.delete()
                    session.bytes = 0L
                }
                Diagnostics.event(if (e is CancellationException) "download.paused" else "download.failed")
                runCatching { status(if (e is CancellationException) "paused" else "failed") }
                downloads.queue.remove(session)
                if (e is CancellationException) note = message(R.string.download_paused)
            }
            if (!session.streaming) {
                if (e is DownloadThrottle) throw UserFailure(message(R.string.download_failed))
                throw e
            }
        } finally {
            session.registerSave = null
            meter?.cancel()
            downloads.queue.admit(downloads.videoLimit)
            session.worker = null
            if (!session.streaming) withContext(NonCancellable) {
                reload()
                if (session.completed && pendingPlayback == session.token)
                    media.firstOrNull { it.s("id") == session.mediaId }?.let { select(it) }
            }
        }
    }
}
