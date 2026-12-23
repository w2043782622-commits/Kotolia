package com.siulyn.kotolia.playback

import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.Downloading
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.downloads.downloadVideo
import com.siulyn.kotolia.downloads.downloadableExtension

@Composable
internal fun PlayerDownload(store: LibraryStore, media: RowData, session: PlaybackSession) {
    if (media.s("kind") != "online_stream" || session.live || store.streamCache?.live == true) return
    val source = media.s("url")
    if (!remember(source) { downloadableExtension(source) != null }) return
    val active = store.saving?.takeIf { it.source == source || it.mediaId == media.s("id") }
    val saved = remember(store.state, media) {
        store.media.any { it.s("kind") == "downloaded" && (it.s("id") == media.s("id") || it.s("url") == source) }
    }
    val resume = remember(store.state, source) { store.state.list("tasks").any { it.s("url") == source } }
    if (saved || active?.completed == true) return
    val downloading = if (active?.queued == true) stringResource(R.string.download_queued) else stringResource(R.string.download_speed_prefix) + store.downloadPercent + "%"
    IconButton(
        onClick = { store.downloadVideo(source, media.s("title"), session.position) },
        modifier = Modifier.testTag("player.download"),
        enabled = active == null,
    ) {
        when {
            active != null -> {
                val ring = Modifier.size(22.dp).semantics { contentDescription = downloading }
                if (store.downloadPercent == 0) CircularProgressIndicator(modifier = ring, strokeWidth = 2.dp)
                else CircularProgressIndicator(progress = { store.downloadPercent / 100f }, modifier = ring, strokeWidth = 2.dp)
            }
            resume -> Icon(Icons.Rounded.Downloading, stringResource(R.string.resume))
            else -> Icon(Icons.Rounded.Download, stringResource(R.string.download))
        }
    }
}
