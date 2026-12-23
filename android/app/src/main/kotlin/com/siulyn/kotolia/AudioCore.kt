package com.siulyn.kotolia

import android.content.ContentResolver
import android.net.Uri
import android.provider.OpenableColumns
import java.io.IOException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runInterruptible

internal object AudioCore {
    init {
        System.loadLibrary("kotolia_audio_jni")
    }

    external fun call(directory: String, data: ByteArray, fd: Int = -1, offset: Long = 0, size: Long = 0): ByteArray

    external fun remote(request: ByteArray, output: ByteArray?): ByteArray?

    external fun push(session: String, data: ByteArray, count: Int): Int

    external fun createSchedule(boundaries: LongArray): Long
    external fun pickWindow(handle: Long, position: Long, interrupted: Boolean, result: LongArray)
    external fun commitWindow(handle: Long, index: Int, deferred: Boolean, completed: LongArray): Int
    external fun destroySchedule(handle: Long)

    private external fun waveform(
        fd: Int,
        offset: Long,
        size: Long,
        format: Int,
        thread: Thread,
    ): FloatArray?

    suspend fun read(resolver: ContentResolver, uri: Uri): Pair<String, FloatArray?> =
        runInterruptible(Dispatchers.IO) {
            var name = uri.lastPathSegment ?: "video"
            try {
                if (uri.scheme != "file")
                    resolver
                        .query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                        ?.use {
                            val column = it.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                            if (column >= 0 && it.moveToFirst()) name = it.getString(column) ?: name
                        }
                // Container values follow kt_audio_format in kotolia_audio.h.
                val format =
                    when (name.substringAfterLast('.').lowercase()) {
                        "webm",
                        "mkv" -> 1
                        "flv" -> 2
                        "ts",
                        "mts" -> 3
                        else -> 0
                    }
                val peaks =
                    resolver.openAssetFileDescriptor(uri, "r")?.use {
                        waveform(
                            it.parcelFileDescriptor.fd,
                            it.startOffset,
                            it.length,
                            format,
                            Thread.currentThread(),
                        )
                    }
                name to peaks
            } catch (_: IOException) {
                name to null
            } catch (_: SecurityException) {
                name to null
            } catch (_: IllegalArgumentException) {
                name to null
            } catch (_: UnsupportedOperationException) {
                name to null
            }
        }
}
