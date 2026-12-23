package com.siulyn.kotolia.models

import com.siulyn.kotolia.core.AppPreferences
import com.siulyn.kotolia.core.LibraryTask
import com.siulyn.kotolia.cloud.CloudHost
import com.siulyn.kotolia.downloads.DownloadHost
import com.siulyn.kotolia.core.SubtitleSnapshot

/** Model choices depend on saved settings, the active provider and the current subtitle version. */
internal interface ModelHost : DownloadHost, CloudHost {
    val preferences: AppPreferences
    val modelManager: ModelManager
    val subtitleSnapshot: SubtitleSnapshot
    val playbackDuration: Long
    val translationDevices: Map<String, String>
    val taskRunning: Boolean
    val stopping: Boolean
    var taskLabel: String
    fun cancel()
    fun perform(kind: LibraryTask, label: String, translating: Boolean = false, work: suspend () -> Unit)

    val subtitleVersion get() = subtitleSnapshot.version
    val target get() = preferences.target
    val language get() = preferences.language
    val packDownload get() = modelManager.download
    val downloadingPack get() = packDownload?.paused == false
}
