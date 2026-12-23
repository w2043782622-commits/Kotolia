package com.siulyn.kotolia.library

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaDataSource
import android.media.MediaMetadataRetriever
import android.net.ConnectivityManager
import android.os.Build
import androidx.core.graphics.scale
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.s
import java.io.File
import java.io.IOException
import java.security.MessageDigest
import kotlinx.coroutines.*
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/** File shares have no posters, so their films show a frame of their own. Frames are read once and kept in the cache. */
internal object RemoteStills {
    private const val block = 512 * 1024
    private const val budget = 32
    private val reading = Mutex()
    private val refused = mutableSetOf<String>()

    private fun folder(store: LibraryStore, server: String) = File(store.app.cacheDir, "stills/$server")

    private fun file(store: LibraryStore, server: MediaServer, source: String): File {
        val name = MessageDigest.getInstance("SHA-256").digest(source.toByteArray()).joinToString("") { "%02x".format(it) }
        return File(folder(store, server.id), "$name.jpg")
    }

    fun forget(store: LibraryStore, server: String) { folder(store, server).deleteRecursively() }

    private fun decode(file: File, large: Boolean) =
        sampled(if (large) 1920 else 720) { BitmapFactory.decodeFile(file.path, it) }

    /** Null when the film cannot be read here, or when reading it would use a metered connection. */
    suspend fun frame(store: LibraryStore, server: MediaServer, source: String, large: Boolean): Bitmap? {
        if (server.isCatalog || !source.startsWith("nas://")) return null
        val target = file(store, server, source)
        withContext(Dispatchers.IO) { if (target.isFile) decode(target, large) else null }?.let { return it }
        // One film at a time leaves the server and the player their bandwidth.
        return reading.withLock {
            withContext(Dispatchers.IO) {
                if (!target.isFile) {
                    if (source in refused || store.app.getSystemService(ConnectivityManager::class.java)?.isActiveNetworkMetered != false)
                        return@withContext null
                    store.playbackTraffic.yieldToPlayer(download = true)
                    val image = extract(server, source)
                    if (image == null) {
                        refused += source
                        return@withContext null
                    }
                    target.parentFile?.mkdirs()
                    val part = File(target.path + ".part")
                    part.outputStream().use { image.compress(Bitmap.CompressFormat.JPEG, 84, it) }
                    part.renameTo(target)
                }
                decode(target, large)
            }
        }
    }

    private fun extract(server: MediaServer, source: String): Bitmap? = runCatching {
        RemoteBlocks(RemoteMedia.openFile(server, source), block, budget).use { blocks ->
            val reader = MediaMetadataRetriever()
            try {
                reader.setDataSource(blocks)
                val length = reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
                val at = (length * 100).coerceAtMost(30_000_000L)
                if (Build.VERSION.SDK_INT >= 27)
                    reader.getScaledFrameAtTime(at, MediaMetadataRetriever.OPTION_CLOSEST_SYNC, 1440, 1440)
                else reader.getFrameAtTime(at, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)?.let {
                    it.scale(1440, (1440L * it.height / it.width).toInt().coerceIn(1, 2880))
                }
            } finally { reader.release() }
        }
    }.getOrNull()
}

/** Reads a server file in blocks and gives up on films that need more than their share to show one frame. */
private class RemoteBlocks(private val file: RemoteMedia.OpenFile, private val block: Int, private var left: Int) : MediaDataSource() {
    private val recent = object : LinkedHashMap<Long, ByteArray>(8, .75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<Long, ByteArray>?) = size > 6
    }

    override fun getSize() = file.length

    @Synchronized
    override fun readAt(position: Long, buffer: ByteArray, offset: Int, size: Int): Int {
        if (position >= file.length) return -1
        val index = position / block
        val bytes = recent[index] ?: run {
            if (left-- <= 0) throw IOException("frame budget")
            ByteArray(minOf(block.toLong(), file.length - index * block).toInt()).also {
                try { file.read(index * block, it) } catch (e: ServerFailure) { throw IOException(e) }
                recent[index] = it
            }
        }
        val from = (position - index * block).toInt()
        val count = minOf(size, bytes.size - from)
        bytes.copyInto(buffer, offset, from, from + count)
        return count
    }

    override fun close() = file.close()
}
