package com.siulyn.kotolia.library

import android.net.wifi.WifiManager
import com.siulyn.kotolia.AudioCore
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.cloud.CredentialVault
import com.siulyn.kotolia.core.*
import com.siulyn.kotolia.downloads.PlaybackDownload
import com.siulyn.kotolia.downloads.downloadVideo
import com.siulyn.kotolia.downloads.fetchRanges
import com.siulyn.kotolia.downloads.DownloadThrottle
import kotlinx.coroutines.*
import org.json.JSONObject
import java.io.File
import java.util.UUID

internal class MediaServer(
    val id: String = UUID.randomUUID().toString(),
    val kind: String,
    val name: String,
    val address: String,
    val user: String = "",
    val secret: String = "",
    val pin: String = "",
) {
    fun payload() = obj("ID" to id, "Kind" to kind, "Name" to name, "Address" to address,
        "User" to user, "Secret" to secret, "Pin" to pin)
}

internal class MediaAccounts(private val store: LibraryStore) {
    private val vault = CredentialVault("kotolia-media-servers-v1")
    private val prefs = store.app.getSharedPreferences("media-servers", 0)
    private fun decode(id: String): MediaServer {
        val row = JSONObject(vault.decrypt(id, prefs.getString(id, null).orEmpty()))
        return MediaServer(id, row.s("Kind"), row.s("Name"), row.s("Address"), row.s("User"), row.s("Secret"), row.s("Pin"))
    }
    suspend fun find(id: String) = withContext(Dispatchers.IO) { decode(id) }
    suspend fun all() = withContext(Dispatchers.IO) { prefs.all.keys.map(::decode).sortedBy { it.name } }
    suspend fun save(server: MediaServer) = withContext(Dispatchers.IO) {
        val encoded = vault.encrypt(server.id, server.payload().toString())
        check(prefs.edit().putString(server.id, encoded).commit())
    }
    suspend fun remove(id: String) = withContext(Dispatchers.IO) {
        check(prefs.edit().remove(id).commit())
        RemoteStills.forget(store, id)
    }
}

internal class ServerFailure(val code: String, val pin: String = "") : Exception()
internal fun serverError(e: Exception) = when ((e as? ServerFailure)?.code) {
    "invalid" -> R.string.nas_invalid
    "denied" -> R.string.nas_denied
    "unsupported" -> R.string.nas_unsupported
    "changed" -> R.string.nas_changed
    else -> R.string.nas_connect_failed
}

internal object RemoteMedia {
    private fun call(request: RowData, buffer: ByteArray? = null): RowData {
        val res = AudioCore.remote(request.toString().toByteArray(), buffer) ?: throw ServerFailure("failed")
        val row = JSONObject(res.decodeToString())
        if (row.has("error")) throw ServerFailure(row.s("error"), row.s("pin"))
        return row
    }
    suspend fun discover(store: LibraryStore) = withContext(Dispatchers.IO) {
        val lock = store.app.getSystemService(WifiManager::class.java)?.createMulticastLock("Kotolia DLNA")
        try { lock?.acquire(); call(obj("Op" to "discover")).list("items") }
        finally { if (lock?.isHeld == true) lock.release() }
    }
    suspend fun list(server: MediaServer, id: String = "", start: Int = 0, limit: Int = 0) = withContext(Dispatchers.IO) {
        call(obj("Op" to "list", "Server" to server.payload(), "ID" to id, "Start" to start, "Limit" to limit))
    }
    suspend fun search(server: MediaServer, query: String) = withContext(Dispatchers.IO) {
        call(obj("Op" to "search", "Server" to server.payload(), "Query" to query))
    }
    /** A file held open on its server. Every read blocks, so keep it off the main thread. */
    class OpenFile(private val handle: String, val length: Long) : AutoCloseable {
        fun read(offset: Long, into: ByteArray) {
            if (call(obj("Op" to "read", "Handle" to handle, "Offset" to offset), into).getInt("count") != into.size) throw ServerFailure("failed")
        }
        override fun close() { runCatching { call(obj("Op" to "close", "Handle" to handle)) } }
    }
    fun openFile(server: MediaServer, source: String) =
        call(obj("Op" to "open", "Server" to server.payload(), "Source" to source)).let { OpenFile(it.getString("handle"), it.getLong("length")) }
    @OptIn(ExperimentalCoroutinesApi::class)
    private val artworkIO = Dispatchers.IO.limitedParallelism(3)
    private val posters = object : android.util.LruCache<String, android.graphics.Bitmap>(24 * 1024 * 1024) {
        override fun sizeOf(key: String, value: android.graphics.Bitmap) = value.allocationByteCount
    }
    fun cachedPoster(server: MediaServer, id: String): android.graphics.Bitmap? = posters.get(server.id + id)
    suspend fun poster(server: MediaServer, id: String) = cachedPoster(server, id)
        ?: readPoster(server, id)?.also { posters.put(server.id + id, it) }

    /** Sharp enough to fill the stage. Callers keep it, because a few would push every shelf poster out of memory. */
    suspend fun largePoster(server: MediaServer, id: String) = readPoster(server, id, large = true)

    private suspend fun readPoster(server: MediaServer, id: String, large: Boolean = false) = withContext(artworkIO) {
        val bytes = ByteArray(1 shl 20)
        val size = call(obj("Op" to "poster", "Server" to server.payload(), "ID" to id, "Large" to large), bytes).getInt("count")
        val bounds = android.graphics.BitmapFactory.Options().apply { inJustDecodeBounds = true }
        android.graphics.BitmapFactory.decodeByteArray(bytes, 0, size, bounds)
        if (bounds.outWidth !in 1..2048 || bounds.outHeight !in 1..2048) return@withContext null
        bounds.inJustDecodeBounds = false
        while (maxOf(bounds.outWidth, bounds.outHeight) / bounds.inSampleSize.coerceAtLeast(1) > if (large) 2048 else 640)
            bounds.inSampleSize = bounds.inSampleSize.coerceAtLeast(1) * 2
        android.graphics.BitmapFactory.decodeByteArray(bytes, 0, size, bounds)
    }

    private fun downloadCall(request: RowData, buffer: ByteArray? = null): RowData = try {
        call(request, buffer)
    } catch (error: ServerFailure) {
        if (error.code == "throttled") throw DownloadThrottle()
        throw error
    }

    suspend fun transfer(store: LibraryStore, server: MediaServer, session: PlaybackDownload, file: File, ext: String) {
        // Always pair a successful open with close, even when the user dismisses the player mid-dial.
        val opened = withContext(Dispatchers.IO + NonCancellable) {
            session.budget.run(playback = session.startingPlayback(store)) {
                downloadCall(obj("Op" to "open", "Server" to server.payload(), "Source" to session.source))
            }
        }
        val handle = opened.getString("handle")
        try {
            currentCoroutineContext().ensureActive()
            val length = opened.getLong("length")
            session.total = length
            session.rangeValidator = opened.s("validator")
            session.begin(store, "length" to length, "ext" to ext, "source" to session.source,
                "validator" to session.rangeValidator)
            session.fetchRanges(store, file, length, opened.optBoolean("parallel")) { offset, count, chunk ->
                val data = ByteArray(count)
                val read = downloadCall(obj("Op" to "read", "Handle" to handle, "Offset" to offset), data)
                check(read.getInt("count") == count)
                chunk.writeBytes(data)
                session.received.addAndGet(count.toLong())
            }
        } finally {
            withContext(NonCancellable + Dispatchers.IO) {
                runCatching { call(obj("Op" to "close", "Handle" to handle)) }
            }
        }
    }
}

internal suspend fun LibraryStore.remoteTransfer(session: PlaybackDownload, file: File, ext: String) {
    val id = session.source.removePrefix("nas://").substringBefore('/')
    RemoteMedia.transfer(this, MediaAccounts(this).find(id), session, file, ext)
}

internal fun LibraryStore.openRemote(row: RowData, poster: android.graphics.Bitmap? = null, download: Boolean = false) = launch {
    val id = request("add", "url" to row.s("Source"), "title" to (row.fileTitle?.first ?: row.s("Title"))).s("id")
    reload()
    if (download) downloadVideo(row.s("Source"), row.s("Title"), streamId = id)
    else media.firstOrNull { it.s("id") == id }?.let { openMedia(it) }
    if (poster != null) try { rememberServerPoster(id, poster) } catch (_: java.io.IOException) { /* Optional artwork. */ }
}
