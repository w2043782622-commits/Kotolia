package com.siulyn.kotolia.library

import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.util.LruCache
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Folder
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.core.graphics.scale
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.shared.Ambient
import com.siulyn.kotolia.shared.ambient
import java.io.File
import kotlinx.coroutines.*

private val covers = object : LruCache<String, Bitmap>(40 * 1024 * 1024) {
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

/** Read the saved artwork or a frame of the film. Featured covers are sharp enough to fill the stage. */
@Composable
internal fun rememberCover(store: LibraryStore, item: RowData, featured: Boolean = false): Bitmap? {
    val path = item.s("path")
    val reference = item.s("reference")
    val context = LocalContext.current
    val id = item.s("id")
    val poster = item.s("poster")
    val server = store.remote.named(item.serverId)
    val key = "$id:$path:$reference:$poster:${server?.id}:${store.coverRevision}:$featured"
    // The small picture is often in memory already. It stands in until the large one has been read.
    fun ready() = covers.get(key) ?: (if (featured) covers.get(key.removeSuffix("true") + "false") else null)
        ?: server?.takeIf { poster.isNotEmpty() }?.let { RemoteMedia.cachedPoster(it, poster) }
    val frame by produceState(ready(), key) {
        value = ready()
        if (covers.get(key) != null) return@produceState
        if (server != null && poster.isNotEmpty()) {
            suspend fun read(load: suspend () -> Bitmap?) = try { load() }
                catch (e: CancellationException) { throw e }
                catch (_: Exception) { null }
            read { RemoteMedia.poster(server, poster) }?.let { value = it }
            if (featured) read { RemoteMedia.largePoster(server, poster) }?.let { covers.put(key, it); value = it }
            if (value != null) return@produceState
        }
        value = withContext(frames) {
            val saved = File(store.root, "covers/$id.jpg")
            if (saved.isFile) sampled { android.graphics.BitmapFactory.decodeFile(saved.path, it) }?.let {
                covers.put(key, it)
                return@withContext it
            }
            if (item.s("kind") == "online_stream") return@withContext server
                ?.let { RemoteStills.frame(store, it, item.s("url"), featured) }?.also { covers.put(key, it) }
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
                    val width = if (featured) 1440 else 480
                    val frame = if (Build.VERSION.SDK_INT >= 27)
                        reader.getScaledFrameAtTime(at, MediaMetadataRetriever.OPTION_CLOSEST_SYNC, width, if (featured) 1440 else 270)
                    else reader.getFrameAtTime(at, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)?.let {
                        it.scale(width, (width.toLong() * it.height / it.width).toInt().coerceIn(1, width * 2))
                    }
                    frame?.also { covers.put(key, it) }
                } finally { reader.release() }
            }.getOrNull()
        }
    }
    return frame
}

private val ambients = LruCache<String, Ambient>(64)

/** Colour sampled from the small cover, so every page of the stage can be tinted before it is shown. */
@Composable
internal fun rememberAmbient(store: LibraryStore, item: RowData): Ambient {
    val cover = rememberCover(store, item)
    val key = ambientKey(store, item)
    val value by produceState(ambients.get(key) ?: Ambient.Default, key, cover) {
        if (cover != null) value = ambients.get(key)
            ?: withContext(Dispatchers.Default) { cover.ambient() }.also { ambients.put(key, it) }
    }
    return value
}

private fun ambientKey(store: LibraryStore, item: RowData) = item.s("id") + item.s("poster") + store.coverRevision

/** Read a server's picture and its colours ahead of the page that shows them. */
internal suspend fun warmCover(store: LibraryStore, item: RowData) {
    val server = store.remote.named(item.serverId) ?: return
    val poster = item.s("poster").ifEmpty { return }
    val picture = try { RemoteMedia.poster(server, poster) }
        catch (e: CancellationException) { throw e }
        catch (_: Exception) { null } ?: return
    val key = ambientKey(store, item)
    if (ambients.get(key) == null) ambients.put(key, withContext(Dispatchers.Default) { picture.ambient() })
}

/** Artwork that was not there from the start fades in over its printed cover. */
@Composable
internal fun Artwork(image: Bitmap?, printed: @Composable () -> Unit) {
    val late = remember { image == null }
    val shown by animateFloatAsState(if (image == null) 0f else 1f, tween(if (late) 260 else 0), label = "Artwork")
    if (image == null || shown < 1f) printed()
    if (image != null) Image(image.asImageBitmap(), null, Modifier.fillMaxSize().graphicsLayer { alpha = shown }, contentScale = ContentScale.Crop)
}

@Composable
internal fun VideoCover(store: LibraryStore, item: RowData, modifier: Modifier = Modifier.size(92.dp, 58.dp),
                        featured: Boolean = false, origin: CoverOrigin? = null) {
    val frame = rememberCover(store, item, featured)
    val anchored = if (origin == null) modifier else {
        SideEffect { origin.bitmap = frame; origin.featured = featured }
        modifier.onGloballyPositioned { if (store.openingCover !== origin) origin.bounds = it.boundsInWindow() }
            .alpha(if (store.openingCover === origin) 0f else 1f)
    }
    Box(anchored.clip(RoundedCornerShape(if (featured) 0.dp else 14.dp))) {
        Artwork(frame) { TitleCover(item.displayTitle) }
    }
}

/** A film without artwork gets a printed cover. The same title always has the same colour. */
@Composable
internal fun TitleCover(title: String, folder: Boolean = false) {
    val inks = titleInks(title)
    BoxWithConstraints(Modifier.fillMaxSize().background(Brush.linearGradient(inks)).clipToBounds()) {
        val size = maxOf(maxWidth, maxHeight) * .78f
        val glyph = title.firstOrNull { it.isLetterOrDigit() }?.uppercase()
        val density = LocalDensity.current
        if (folder || glyph == null) Icon(if (folder) Icons.Rounded.Folder else Icons.Rounded.PlayArrow, null,
            Modifier.align(Alignment.Center).size(34.dp), tint = Color.White.copy(.9f))
        else Text(glyph, Modifier.align(Alignment.BottomEnd).wrapContentSize(Alignment.BottomEnd, unbounded = true)
            .offset(x = size * .08f, y = size * .22f).clearAndSetSemantics {}, color = Color.White.copy(.2f), fontWeight = FontWeight.Black,
            fontSize = with(density) { size.toSp() }, lineHeight = with(density) { size.toSp() }, maxLines = 1)
    }
}

internal fun titleInks(title: String) = inkPairs[(title.hashCode() and 0xffff) % inkPairs.size]

private val inkPairs = listOf(
    0xFF0F5CB0 to 0xFF083870, 0xFF1C7C8C to 0xFF0B3E52, 0xFFC4553F to 0xFF6B1D28, 0xFF5B55B5 to 0xFF2A2560,
    0xFF2F7D5B to 0xFF123F34, 0xFFB07A2A to 0xFF5C3514, 0xFF9A4A7F to 0xFF4A1F47, 0xFF4B6C8F to 0xFF1D3049,
).map { listOf(Color(it.first), Color(it.second)) }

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
