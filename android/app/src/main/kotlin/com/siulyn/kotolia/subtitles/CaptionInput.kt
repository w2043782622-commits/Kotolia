package com.siulyn.kotolia.subtitles

import androidx.annotation.StringRes
import com.siulyn.kotolia.R
import com.siulyn.kotolia.core.address
import com.siulyn.kotolia.core.CaptionRequest
import com.siulyn.kotolia.core.WindowResult
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.downloads.transfer
import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
import java.net.URL

internal enum class AudioCommand(val operation: String) {
    Playlist("playlist"), Ranges("rangePlan"), Resume("resumePlan"),
    NextRange("streamRange"), Cipher("streamCipher"),
}

/** A reader can borrow cached data, but cannot replace a selection or update task state. */
internal interface CaptionInput {
    val root: File
    val preview: String?
    val waitingForCache: Boolean
    val webLive: Boolean
    val playbackDuration: Long
    fun message(@StringRes id: Int): String
    fun audioURL(source: String): URL
    fun cachedPart(source: String, address: URL): File?
    suspend fun cachedRange(url: URL, validator: String, length: Long, start: Long, count: Int): ByteArray?
    suspend fun yieldToPlayer()
    suspend fun manifest(url: URL, file: File): URL
    suspend fun request(command: AudioCommand, vararg args: Pair<String, Any>): RowData
}

internal class PlaybackInput(private val store: CaptionHost) : CaptionInput, CaptionRuntime {
    override val captionPosition get() = store.captionPosition
    override val connection get() = store.captionTask.connection
    override fun translationPosition(media: String, token: String) = store.prepareTranslation(media, token).second
    override fun setAttempt(attempt: WindowAttempt?) { store.captionTask.attempt = attempt }
    override fun setCoverage(coverage: WindowCoverage) { store.captions.coverage = coverage }
    override suspend fun readWindow(config: CaptionRequest, args: Array<Pair<String, Any>>) =
        WindowResult(store.request(config.operation, *args))
    override suspend fun activeStream() = store.request("status").s("stream")
    override suspend fun interruptWindow(token: String) { store.request("interruptWindow", "session" to token) }
    override suspend fun refreshAfterSeek(media: String) { store.refreshSubtitles(media) }


    override val root get() = store.root
    override val preview get() = store.selectedMedia?.preview
    override val waitingForCache get() = store.selectedMedia?.isWaitingForCache == true
    override val webLive get() = store.webLive
    override val playbackDuration get() = store.playbackDuration
    override fun audioURL(source: String) = URL(address(source) { message(R.string.enter_a_valid_url) })
    override fun message(@StringRes id: Int) = store.message(id)
    override suspend fun yieldToPlayer() = store.playbackTraffic.yieldToPlayer()

    override suspend fun manifest(url: URL, file: File): URL {
        var resolved = url
        store.transfer(url.toString(), file, limit = 8L * 1024 * 1024, responseUrl = { resolved = it })
        return resolved
    }

    override suspend fun request(command: AudioCommand, vararg args: Pair<String, Any>) =
        store.request(command.operation, *args)

    override fun cachedPart(source: String, address: URL) =
        store.saving?.takeIf { it.source == source }?.cachedParts?.get(address.toString())

    // Called on the range reader's IO dispatcher. Recheck ownership after the asynchronous query.
    override suspend fun cachedRange(
        url: URL, validator: String, length: Long, start: Long, count: Int,
    ): ByteArray? {
        val download = store.saving ?: return null
        if (download.source != url.toString() || download.endpoint.isEmpty() || download.finalizing ||
            download.total != length || download.rangeValidator != validator) return null
        val state = store.request("previewRange", "token" to download.token, "length" to length, "start" to start, "count" to count)
        if (!state.optBoolean("ready") || store.saving !== download || download.finalizing) return null
        return try {
            RandomAccessFile(File(root, "incoming/" + download.key), "r").use { file ->
                file.seek(start)
                ByteArray(count).also { file.readFully(it) }
            }
        } catch (_: IOException) { null }
    }
}
