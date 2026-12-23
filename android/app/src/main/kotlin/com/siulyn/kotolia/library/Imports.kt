package com.siulyn.kotolia.library

import com.siulyn.kotolia.core.CoreCommand
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import androidx.core.net.toUri
import com.siulyn.kotolia.R
import com.siulyn.kotolia.core.UserFailure
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.LibraryTask
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.diagnostics.Diagnostics
import java.io.File
import java.util.UUID
import kotlinx.coroutines.*

private fun LibraryStore.releaseUnused(reference: String) {
    if (reference.isEmpty() || media.any { it.s("reference") == reference }) return
    runCatching {
        app.contentResolver.releasePersistableUriPermission(reference.toUri(), Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }
}

internal fun LibraryStore.removeMedia(item: RowData) = launch {
    request(CoreCommand.deleteMedia(item.s("id")))
    reload()
    releaseUnused(item.s("reference"))
}

internal fun LibraryStore.openMedia(item: RowData, origin: CoverOrigin? = null) {
    fun open() {
        openingCover = origin?.takeIf { selectedMedia == null && it.bitmap != null && !it.bounds.isEmpty }
        select(item)
    }
    if (item.s("reference").isEmpty()) return open()
    val previous = id
    launch {
        try {
            request(CoreCommand.checkOriginal(item.s("id")))
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            note = message(R.string.reselect_original_video)
            return@launch
        }
        if (id == previous) open()
    }
}

private fun LibraryStore.videoName(uri: Uri): String = runCatching {
    app.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
        ?.use { if (it.moveToFirst()) it.getString(0) else null }
}.getOrNull()?.takeIf { it.isNotBlank() } ?: message(R.string.video_mp4)

internal fun LibraryStore.importVideo(uri: Uri) = perform(LibraryTask.Import, message(R.string.opening_video)) {
    val ref = uri.toString()
    val linked = try {
        withContext(Dispatchers.IO) {
            val resolver = app.contentResolver
            check(uri.scheme == "content")
            val tree = if (android.provider.DocumentsContract.isTreeUri(uri))
                android.provider.DocumentsContract.buildTreeDocumentUri(uri.authority!!,
                    android.provider.DocumentsContract.getTreeDocumentId(uri)) else null
            if (tree == null || resolver.persistedUriPermissions.none { it.uri == tree && it.isReadPermission }) {
                resolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
                check(resolver.persistedUriPermissions.any { it.uri == uri && it.isReadPermission })
            }
            request(CoreCommand.linkOriginal(videoName(uri), ref))
        }
    } catch (e: CancellationException) {
        throw e
    } catch (_: Exception) {
        releaseUnused(ref)
        Diagnostics.event("import.copy_required")
        copyOffer = uri
        return@perform
    }
    reload()
    releaseUnused(linked.s("previous"))
    select(media.first { it.s("id") == linked.s("id") })
}

internal fun LibraryStore.copyVideo(uri: Uri) =
    perform(LibraryTask.Copy, message(R.string.copying_video)) {
        val info =
            withContext(Dispatchers.IO) {
                val resolver = app.contentResolver
                val name = videoName(uri)
                val ext =
                    name.substringAfterLast('.', "mp4").lowercase().takeIf {
                        it.matches(Regex("[a-z0-9]{1,6}"))
                    } ?: "mp4"
                val path = "media/${UUID.randomUUID()}.$ext"
                val dest = File(root, path)
                try {
                    resolver.openInputStream(uri)?.use { input ->
                        dest.outputStream().use { output ->
                            val bytes = ByteArray(65536)
                            while (true) {
                                ensureActive()
                                val n = input.read(bytes)
                                if (n < 0) break
                                output.write(bytes, 0, n)
                            }
                        }
                    } ?: throw UserFailure(message(R.string.unable_to_read_video))
                } catch (e: Exception) {
                    dest.delete()
                    throw e
                }
                name to path
            }
        val result =
            withContext(NonCancellable) {
                try {
                    request(CoreCommand.addFile(info.first, info.second))
                } catch (e: Exception) {
                    File(root, info.second).delete()
                    throw e
                }
            }
        reload()
        select(media.first { it.s("id") == result.s("id") })
    }
