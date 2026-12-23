package com.siulyn.kotolia.subtitles

import com.siulyn.kotolia.core.CoreCommand
import android.graphics.BitmapFactory
import android.util.Base64
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import com.siulyn.kotolia.core.*
import kotlinx.coroutines.*
import org.json.JSONArray
import java.net.HttpURLConnection
import java.net.URL

private class CaptionReader {
    private var left = 8 * 1024 * 1024
    suspend fun read(link: URL): String = withContext(Dispatchers.IO) {
        require(link.userInfo == null && (link.protocol == "https" ||
            link.protocol == "http" && link.host == "127.0.0.1"))
        val connection = link.openConnection() as HttpURLConnection
        connection.instanceFollowRedirects = false
        connection.connectTimeout = 4000
        connection.readTimeout = 5000
        try {
            check(connection.responseCode == 200)
            val output = java.io.ByteArrayOutputStream()
            connection.inputStream.use { input ->
                val buffer = ByteArray(16384)
                while (true) {
                    ensureActive()
                    val count = input.read(buffer)
                    if (count < 0) break
                    left -= count
                    check(left >= 0)
                    output.write(buffer, 0, count)
                }
            }
            output.toByteArray().decodeToString(throwOnInvalidSequence = true)
        } finally { connection.disconnect() }
    }
}

internal suspend fun CaptionHost.discoverTracks(item: MediaRecord): List<SubtitleTrack> {
    val id = item.id
    if (!item.stream)
        return request(CoreCommand.Subtitles.embeddedTracks(id, target)).list("tracks").map(::SubtitleTrack)
    val base = URL(item.url)
    val tracks = item.row.list("webTracks").filter { it.optInt("associated") == 1 }.toMutableList()
    if (base.path.endsWith(".m3u8", true)) {
        try {
            val transfer = listOfNotNull(streamCache, saving).firstOrNull { it.source == base.toString() }
            val master = if (transfer == null) CaptionReader().read(base) else {
                withTimeoutOrNull(5000) {
                    while (transfer.captionManifest == null && transfer.worker != null) delay(50)
                    transfer.captionManifest
                }.orEmpty()
            }
            if (master.contains("TYPE=SUBTITLES")) {
                request(CoreCommand.Subtitles.playlistTracks(master, target)).list("tracks").forEach {
                    tracks.add(it.put("url", URL(base, it.s("url")).toString()))
                }
            }
        } catch (e: CancellationException) { throw e } catch (_: Exception) { /* No usable rendition. */ }
    }
    return request(CoreCommand.Subtitles.rankTracks(tracks, target)).list("tracks").map(::SubtitleTrack)
}

/** A zero generation is a manual choice on a fresh video. Only discovery has no selection. */
internal fun trackSelection(generation: Long?): Array<Pair<String, Any>> =
    if (generation == null) arrayOf("manualTrack" to false)
    else arrayOf("manualTrack" to true, "selectionGeneration" to generation)

internal suspend fun CaptionHost.useTrack(
    item: MediaRecord, track: SubtitleTrack, revision: Long, generation: Long? = null,
): Boolean {
    val key = item.id
    if (key != id || revision != studioRevision) return false
    val selection = trackSelection(generation)
    val index = track.index
    if (index != null) {
        val result = request(CoreCommand.Subtitles.useEmbedded(key, index, selection))
        if (key != id || revision != studioRevision) return false
        if (track.picture) {
            val rows = result.list("pictures")
            if (rows.isEmpty()) return false
            subtitles.showPictures(track.key, rows)
            return true
        }
        return result.optBoolean("saved")
    }
    val link = URL(track.url)
    val reader = CaptionReader()
    val text = reader.read(link)
    if (key != id || revision != studioRevision) return false
    val segments = JSONArray()
    if (text.startsWith("#EXTM3U")) {
        val parts = request(CoreCommand.Subtitles.playlistParts(text)).list("parts")
        if (parts.isEmpty()) return false
        for (part in parts) {
            if (key != id || revision != studioRevision) return false
            val child = URL(link, part.s("url"))
            require(child.protocol == link.protocol && child.host == link.host && child.port == link.port)
            segments.put(obj("duration" to part.optLong("duration"), "content" to reader.read(child)))
        }
    } else segments.put(obj("content" to text))
    if (key != id || revision != studioRevision) return false
    return request(CoreCommand.Subtitles.useText(key, segments, track.language, selection)).optBoolean("saved")
}

@Composable
internal fun PictureOverlay(rows: List<RowData>, time: Long) {
    val i = rows.binarySearch { it.optLong("start").compareTo(time) }.let { if (it < 0) -it - 2 else it }
    val row = rows.getOrNull(i)?.takeIf { time < it.optLong("end") } ?: return
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val width = row.optInt("width").coerceAtLeast(1)
        val height = row.optInt("height").coerceAtLeast(1)
        val scale = minOf(maxWidth / width, maxHeight / height)
        for (rect in row.list("images")) {
            val image by produceState<androidx.compose.ui.graphics.ImageBitmap?>(null, rect) {
                value = withContext(Dispatchers.Default) {
                    val raw = Base64.decode(rect.s("png"), Base64.DEFAULT)
                    BitmapFactory.decodeByteArray(raw, 0, raw.size)?.asImageBitmap()
                }
            }
            image?.let {
                Image(it, null, Modifier.offset((maxWidth - scale * width) / 2 + scale * rect.optInt("x"),
                    (maxHeight - scale * height) / 2 + scale * rect.optInt("y"))
                    .size(scale * rect.optInt("w"), scale * rect.optInt("h")), contentScale = ContentScale.FillBounds)
            }
        }
    }
}
