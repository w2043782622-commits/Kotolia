package com.siulyn.kotolia.library

import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.util.LruCache
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Public
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.core.graphics.scale
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.s
import java.io.File
import kotlinx.coroutines.*

private val covers = object : LruCache<String, Bitmap>(8 * 1024 * 1024) {
    override fun sizeOf(key: String, value: Bitmap) = value.allocationByteCount
}
@OptIn(ExperimentalCoroutinesApi::class)
private val frames = Dispatchers.IO.limitedParallelism(2)

/** Keep the artwork already on screen, including its position before the library leaves composition. */
internal class CoverOrigin {
    var bounds = Rect.Zero
    var bitmap: Bitmap? = null
    var featured = false
}

@Composable
internal fun VideoCover(store: LibraryStore, item: RowData, modifier: Modifier = Modifier.size(92.dp, 58.dp),
                        featured: Boolean = false, origin: CoverOrigin? = null) {
    val path = item.s("path")
    val reference = item.s("reference")
    val context = LocalContext.current
    val id = item.s("id")
    val key = "$id:$path:$reference:${store.coverRevision}:$featured"
    val frame by produceState(covers.get(key), key) {
        value = covers.get(key)
        if (value != null) return@produceState
        value = withContext(frames) {
            val saved = File(store.root, "covers/$id.jpg")
            if (saved.isFile) sampled { android.graphics.BitmapFactory.decodeFile(saved.path, it) }?.let {
                covers.put(key, it)
                return@withContext it
            }
            if (item.s("kind") == "online_stream") return@withContext null
            val file = File(store.root, path)
            if (reference.isEmpty() && !file.isFile) return@withContext null
            runCatching {
                val reader = MediaMetadataRetriever()
                try {
                    if (reference.isEmpty()) reader.setDataSource(file.path)
                    else reader.setDataSource(context, Uri.parse(reference))
                    val length = reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
                    val timestamp = runCatching { File(store.root, "covers/$id.time").readText().toLong() }.getOrNull()
                    val at = timestamp?.coerceIn(0, length)?.times(1000) ?: (length * 100).coerceAtMost(30_000_000L)
                    val width = if (featured) 960 else 320
                    val frame = if (Build.VERSION.SDK_INT >= 27)
                        reader.getScaledFrameAtTime(at, MediaMetadataRetriever.OPTION_CLOSEST_SYNC, width, if (featured) 960 else 180)
                    else reader.getFrameAtTime(at, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)?.let {
                        it.scale(width, (width.toLong() * it.height / it.width).toInt().coerceIn(1, width * 2))
                    }
                    frame?.also { covers.put(key, it) }
                } finally { reader.release() }
            }.getOrNull()
        }
    }
    val hue = (item.collectionId.hashCode() and 0xffff) % 360f
    val gradient = Brush.linearGradient(listOf(Color.hsv(hue, .46f, .56f), Color.hsv((hue + 32f) % 360f, .66f, .28f)))
    val anchored = if (origin == null) modifier else {
        SideEffect { origin.bitmap = frame; origin.featured = featured }
        modifier.onGloballyPositioned { if (store.openingCover !== origin) origin.bounds = it.boundsInWindow() }
            .alpha(if (store.openingCover === origin) 0f else 1f)
    }
    Box(anchored.clip(RoundedCornerShape(if (featured) 0.dp else 12.dp)).background(gradient),
        contentAlignment = Alignment.Center) {
        val image = frame
        if (image != null) Image(image.asImageBitmap(), null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
        else Icon(
            if (item.s("kind") == "online_stream") Icons.Rounded.Public else Icons.Rounded.PlayArrow,
            null, tint = Color.White.copy(alpha = .85f),
        )
    }
}

@Composable
internal fun SeriesArtwork(store: LibraryStore, id: String, modifier: Modifier, featured: Boolean = false) {
    if (id !in store.seriesArtwork) return
    val key = "$id:${store.coverRevision}"
    val image by produceState(covers.get(key), key) {
        value = covers.get(key) ?: withContext(frames) {
            sampled { android.graphics.BitmapFactory.decodeFile(File(store.root, "covers/$id.jpg").path, it) }
                ?.also { covers.put(key, it) }
        }
    }
    image?.let { Image(it.asImageBitmap(), null, modifier.clip(RoundedCornerShape(if (featured) 0.dp else 14.dp)), contentScale = ContentScale.Crop) }
}
