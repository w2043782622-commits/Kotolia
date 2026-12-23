package com.siulyn.kotolia.library

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.os.Build
import android.util.AtomicFile
import android.util.Base64
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.res.stringResource
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import java.io.File
import kotlinx.coroutines.*

private fun LibraryStore.cover(id: String, ext: String) = File(root, "covers/$id.$ext")

internal fun sampled(limit: Int = 960, read: (BitmapFactory.Options) -> Bitmap?): Bitmap? {
    val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
    read(options)
    if (options.outWidth <= 0 || options.outHeight <= 0) return null
    options.inJustDecodeBounds = false
    options.inSampleSize = 1
    while (maxOf(options.outWidth, options.outHeight) / options.inSampleSize > limit) options.inSampleSize *= 2
    return read(options)
}

private fun LibraryStore.writeCover(id: String, image: Bitmap) {
    val target = cover(id, "jpg")
    target.parentFile?.mkdirs()
    val file = AtomicFile(target)
    val stream = file.startWrite()
    try {
        check(image.compress(Bitmap.CompressFormat.JPEG, 85, stream))
        file.finishWrite(stream)
    } catch (error: Exception) {
        file.failWrite(stream)
        throw error
    }
}

internal suspend fun LibraryStore.rememberServerPoster(id: String, bitmap: Bitmap) {
    withContext(Dispatchers.IO) {
        if (!cover(id, "jpg").exists() && !cover(id, "time").exists()) writeCover(id, bitmap)
    }
    coverRevision++
}

internal suspend fun LibraryStore.webCover(id: String, encoded: String, time: Long) {
    withContext(Dispatchers.IO) {
        runCatching {
            if (cover(id, "jpg").exists() || cover(id, "time").exists()) return@runCatching
            cover(id, "time").apply { parentFile?.mkdirs(); writeText(time.coerceAtLeast(0).toString()) }
            if (encoded.length !in 1..256000) return@runCatching
            val bytes = Base64.decode(encoded, Base64.DEFAULT)
            sampled { BitmapFactory.decodeByteArray(bytes, 0, bytes.size, it) }?.let { writeCover(id, it) }
        }
    }
    coverRevision++
}

internal fun LibraryStore.updateCover(id: String, image: (() -> Bitmap?)?) {
    launch {
        val ok = withContext(Dispatchers.IO) {
            runCatching {
                if (image != null) writeCover(id, checkNotNull(image()))
                else cover(id, "jpg").let { check(!it.exists() || it.delete()) }
                cover(id, "time").delete()
            }.isSuccess
        }
        coverRevision++
        if (ok && id.startsWith("series:")) {
            seriesArtwork = if (image == null) seriesArtwork - id else seriesArtwork + id
        }
        note = message(if (ok) R.string.cover_saved else R.string.cover_failed)
    }
}

@Composable
internal fun rememberCoverPicker(store: LibraryStore, id: String): () -> Unit {
    val picker = rememberLauncherForActivityResult(PickVisualMedia()) { uri ->
        if (uri != null) store.updateCover(id) {
            val resolver = store.app.contentResolver
            if (Build.VERSION.SDK_INT >= 28) {
                ImageDecoder.decodeBitmap(ImageDecoder.createSource(resolver, uri)) { decoder, info, _ ->
                    decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                    val size = maxOf(info.size.width, info.size.height)
                    if (size > 960) decoder.setTargetSampleSize((size + 959) / 960)
                }
            } else sampled { opts -> resolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, opts) } }
        }
    }
    return { picker.launch(PickVisualMediaRequest(PickVisualMedia.ImageOnly)) }
}

internal suspend fun LibraryStore.reconcileSeriesArtwork() {
    if (!checkedSeriesArtwork || seriesArtwork.isNotEmpty()) {
        if (!checkedSeriesArtwork) {
            checkedSeriesArtwork = true
            val saved = withContext(Dispatchers.IO) {
                File(root, "covers").list().orEmpty().filter { it.startsWith("series:") && it.endsWith(".jpg") }
                    .map { it.removeSuffix(".jpg") }.toSet()
            }
            seriesArtwork = seriesArtwork + saved
        }
        val removed = seriesArtwork - state.list("series").map { it.s("id") }.toSet()
        if (removed.isNotEmpty()) {
            seriesArtwork = seriesArtwork - removed
            withContext(Dispatchers.IO) { removed.forEach { File(root, "covers/$it.jpg").delete() } }
        }
    }
}
