package com.siulyn.kotolia.library

import android.app.Application
import com.siulyn.kotolia.downloads.DownloadHost

/** Media servers need private storage, network state and the traffic budget shared with playback. */
internal interface ServerHost : DownloadHost {
    val app: Application
}
