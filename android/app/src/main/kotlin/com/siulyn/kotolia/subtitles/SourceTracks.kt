package com.siulyn.kotolia.subtitles

import android.graphics.BitmapFactory
import android.util.Base64
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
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

internal suspend fun LibraryStore.discoverTracks(item: RowData): List<RowData> {
    val id = item.s("id")
    if (item.s("kind") != "online_stream")
        return request("embeddedTracks", "id" to id, "target" to target).list("tracks")
    val base = URL(item.s("url"))
    val tracks = item.list("webTracks").filter { it.optInt("associated") == 1 }.toMutableList()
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
                request("captionPlan", "content" to master, "target" to target).list("tracks").forEach {
                    tracks.add(it.put("url", URL(base, it.s("url")).toString()))
                }
            }
        } catch (e: CancellationException) { throw e } catch (_: Exception) { /* No usable rendition. */ }
    }
    return request("captionPlan", "target" to target, "tracks" to JSONArray(tracks)).list("tracks")
}

internal suspend fun LibraryStore.useTrack(item: RowData, track: RowData, manual: Boolean): Boolean {
    val key = item.s("id")
    if (key != id) return false
    if (track.has("index")) {
        val result = request("embeddedTracks", "id" to key, "index" to track.getInt("index"), "manualTrack" to manual)
        if (key != id) return false
        if (track.optInt("picture") == 1) {
            val rows = result.list("pictures")
            if (rows.isEmpty()) return false
            pictureCues = rows
            pictureTrack = track.trackKey
            return true
        }
        return result.optBoolean("saved")
    }
    val link = URL(track.s("url"))
    val reader = CaptionReader()
    val text = reader.read(link)
    val segments = JSONArray()
    if (text.startsWith("#EXTM3U")) {
        val parts = request("captionPlan", "content" to text).list("parts")
        if (parts.isEmpty()) return false
        for (part in parts) {
            if (key != id) return false
            val child = URL(link, part.s("url"))
            require(child.protocol == link.protocol && child.host == link.host && child.port == link.port)
            segments.put(obj("duration" to part.optLong("duration"), "content" to reader.read(child)))
        }
    } else segments.put(obj("content" to text))
    if (key != id) return false
    return request("reuseText", "id" to key, "language" to track.s("language"),
        "manualTrack" to manual, "segments" to segments).optBoolean("saved")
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
