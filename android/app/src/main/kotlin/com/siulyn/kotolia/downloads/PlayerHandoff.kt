package com.siulyn.kotolia.downloads

import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.CoreCommand
import com.siulyn.kotolia.R
import com.siulyn.kotolia.core.s
import java.io.File
import org.json.JSONObject

/** Sends preview requests and hands a ready stream to the player. Only this adapter selects an item. */
internal class PlayerHandoff(private val store: DownloadHost) : DownloadRuntime {
    override val cacheToken get() = store.selectedMedia?.cacheToken
    override val playbackTraffic get() = store.playbackTraffic
    override var pendingPlayback: String? by store::pendingPlayback
    override fun message(id: Int) = store.message(id)
    override fun launch(work: suspend () -> Unit) = store.launch(work)
    override fun attachPreview(session: PlaybackDownload) = store.attachPreview(session)
    override fun finishCacheWait(token: String) = store.finishCacheWait(token)
    override fun playWhenDownloaded() { store.note = message(R.string.play_when_downloaded) }

    override suspend fun transferFile(session: PlaybackDownload, file: File) {
        store.transfer(session.source, file, video = session)
    }

    override suspend fun open(session: PlaybackDownload, vararg args: Pair<String, Any>) =
        store.request("previewOpen", "id" to session.key, "token" to session.token,
            "onDemand" to session.onDemand, *args).s("url")

    override suspend fun next(session: PlaybackDownload, done: Int, save: Boolean, parallel: Boolean): RowData {
        val limited = session.budget.limited || playbackTraffic.lowBuffer
        return store.request("previewNext", "token" to session.token, "done" to done, "save" to save,
            "wait" to session.onDemand, "parallel" to parallel,
            "connections" to if (limited) 1 else store.downloads.segmentLimit)
    }

    override suspend fun show(session: PlaybackDownload): Unit = with(session) {
        if (store.pendingPlayback != token || session !in store.transfers) return
        val selected = store.selectedMedia
        if (selected?.preview == endpoint) {
            store.pendingPlayback = null
            if (selected.inlineCaptions) store.select(selected.forPlayer().row)
            return
        }
        if (mediaId.isEmpty()) mediaId = store.request(CoreCommand.addPlayable(source, title)).s("id")
        store.reload()
        if (store.pendingPlayback != token || session !in store.transfers) return
        val item = store.playableMedia.first { it.s("id") == mediaId }
        val row = JSONObject(item.toString())
        if (item.s("kind") == "online_stream") row.put("preview", endpoint)
        if (store.id == mediaId) row.put("position", store.playbackMs)
        else if (requestedStart > 0) row.put("position", requestedStart)
        else if (position > 0 && row.optLong("position") == 0L) row.put("position", position)
        store.select(row)
    }
}
