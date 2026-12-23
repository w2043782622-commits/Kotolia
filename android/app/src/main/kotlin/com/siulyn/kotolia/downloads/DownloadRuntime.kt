package com.siulyn.kotolia.downloads

import com.siulyn.kotolia.core.RowData
import kotlinx.coroutines.Job
import androidx.annotation.StringRes
import com.siulyn.kotolia.core.CoreCommand
import com.siulyn.kotolia.R
import com.siulyn.kotolia.core.s
import java.io.File
import org.json.JSONObject

/**
 * What one transfer needs from the app. A transfer never owns the selection.
 * Tests can replace this contract without a library or a player.
 */
internal interface DownloadRuntime {
    val cacheToken: String?
    val playbackTraffic: PlaybackTraffic
    var pendingPlayback: String?
    fun message(@StringRes id: Int): String
    fun launch(work: suspend () -> Unit): Job
    fun attachPreview(session: PlaybackDownload)
    fun finishCacheWait(token: String)
    fun playWhenDownloaded()
    suspend fun transferFile(session: PlaybackDownload, file: File)
    suspend fun open(session: PlaybackDownload, vararg args: Pair<String, Any>): String
    suspend fun next(session: PlaybackDownload, done: Int, save: Boolean, parallel: Boolean): RowData
    suspend fun show(session: PlaybackDownload)
}
