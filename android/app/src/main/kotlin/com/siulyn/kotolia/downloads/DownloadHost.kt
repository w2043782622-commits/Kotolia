package com.siulyn.kotolia.downloads

import com.siulyn.kotolia.core.LibraryAccess
import com.siulyn.kotolia.core.MediaRecord
import com.siulyn.kotolia.core.RowData
import java.io.File

/** The library and player as seen by a transfer. The queue itself stays in [DownloadManager]. */
internal interface DownloadHost : LibraryAccess {
    val root: File
    val downloads: DownloadManager
    val downloadRuntime: DownloadRuntime
    var progress: Float

    val id: String
    val selectedMedia: MediaRecord?
    val playbackMs: Long
    fun select(source: RowData)
    fun close()
    fun attachPreview(session: PlaybackDownload)
    fun detachPreview(session: PlaybackDownload)
    fun finishCacheWait(token: String)

    /** Media servers have their own transport and error text. */
    suspend fun remoteTransfer(session: PlaybackDownload, file: File, ext: String)
    fun remoteFailure(error: Exception): String

    val playbackTraffic get() = downloads.traffic
    val streamCache get() = downloads.preview
    val transfers get() = downloads.queue.transfers
    var pendingPlayback: String?
        get() = downloads.pendingPlayback
        set(value) { downloads.pendingPlayback = value }
    val saving get() = downloads.queue.matching(selectedMedia?.url, id)
    val downloadPercent get() = saving?.percent ?: 0
    val canDownload get() = downloads.queue.hasRoom(downloads.videoLimit)
}
