package com.siulyn.kotolia.downloads

import androidx.compose.runtime.*
import com.siulyn.kotolia.R
import com.siulyn.kotolia.core.UserFailure
import com.siulyn.kotolia.core.checkForUser
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s
import java.io.File
import java.net.URL
import kotlinx.coroutines.*
import kotlinx.coroutines.channels.Channel

internal suspend fun LibraryStore.downloadHls(link: String, target: File, preview: PlaybackDownload) =
    withContext(Dispatchers.IO) {
        var base = URL(link)
        fun resolve(item: String, parent: URL = base): URL {
            val url = URL(parent, item)
            checkForUser(
                item.isNotEmpty() &&
                    url.userInfo == null &&
                    (url.protocol == "https" || parent.protocol == "http" && url.protocol == "http")
            ) {
                message(R.string.invalid_video_segment_url)
            }
            return url
        }
        val manifest = File(target.path + ".m3u8")
        val pieces = File(target.path + ".parts")
        val marker = File(pieces, "playlist")
        var audio: URL? = null
        repeat(4) {
            var redirected = false
            transfer(base.toString(), manifest, limit = 8L * 1024 * 1024, video = preview,
                responseUrl = { redirected = it.toString() != base.toString(); base = it })
            val text = manifest.readText()
            if (preview.captionManifest == null) {
                val safe = !redirected && (base.protocol == "https" || base.host == "127.0.0.1")
                preview.captionManifest = if (safe && text.contains("TYPE=SUBTITLES")) text else ""
            }
            val plan = request("playlist", "content" to text, "inspectLive" to (preview.onDemand && !preview.promoted))
            manifest.delete()
            val next = plan.list("variants").firstOrNull()
            if (next != null) {
                if (next.s("audio").isNotEmpty()) audio = resolve(next.s("audio"))
                base = resolve(next.s("url"))
                return@repeat
            }
            if (plan.optBoolean("live")) {
                preview.live = true
                val plans = org.json.JSONArray().put(plan)
                val bases = mutableListOf(base)
                audio?.let { source ->
                    transfer(source.toString(), manifest, limit = 8L * 1024 * 1024, video = preview,
                        responseUrl = { bases.add(it) })
                    plans.put(request("playlist", "content" to manifest.readText(), "inspectLive" to true))
                    manifest.delete()
                }
                check(!preview.promoted)
                preview.begin(this@downloadHls, "livePlans" to plans)
                val staging = File(target.path + ".live")
                var done = -1
                while (true) {
                    val job = preview.next(this@downloadHls, done)
                    val track = job.getInt("track")
                    val refresh = job.getBoolean("manifest")
                    val url = if (refresh) bases[track] else resolve(job.s("url"), bases[track])
                    transfer(url.toString(), staging, limit = (if (refresh) 8L else 32L) * 1024 * 1024,
                        video = preview, responseUrl = { if (refresh) bases[track] = it })
                    done = job.getInt("index")
                }
            }
            audio?.let { source ->
                var audioBase = source
                transfer(source.toString(), manifest, limit = 8L * 1024 * 1024, video = preview,
                    responseUrl = { audioBase = it })
                val separate = request("playlist", "content" to manifest.readText())
                manifest.delete()
                val parts = plan.getJSONArray("parts")
                plan
                    .put("split", parts.length())
                    .put("audioFragmented", separate.getBoolean("fragmented"))
                for (part in separate.list("parts")) {
                    for (key in listOf("url", "key")) if (part.s(key).isNotEmpty())
                        part.put(key, resolve(part.s(key), audioBase).toString())
                    parts.put(part)
                }
            }
            val snapshot = fingerprint(base.toString() + "\n" + plan)
            if (!marker.exists() || marker.readText() != snapshot) {
                pieces.deleteRecursively()
                pieces.mkdirs()
                marker.writeText(snapshot)
            }
            val parts = plan.list("parts")
            try {
                plan.put("nested", true)
                preview.count = parts.size
                preview.begin(this@downloadHls, "plan" to plan)
                val keys = mutableMapOf<String, File>()
                coroutineScope {
                    val finished = Channel<Pair<Int, Boolean>>(16)
                    var pending = 0
                    var done = -1
                    while (true) {
                        val order = preview.next(this@downloadHls, done, parallel = true)
                        preview.segments = order.getInt("readyCount")
                        val jobs = order.getJSONArray("jobs")
                        repeat(jobs.length()) { slot ->
                            val index = jobs.getInt(slot)
                            val playback = preview.streaming || slot < order.optInt("playbackCount")
                            val url = resolve(parts[index].s("url")).toString()
                            pending++
                            launch {
                                val saved = File(pieces, index.toString())
                                if (!saved.isFile) {
                                    val tmp = File(pieces, "$index.tmp")
                                    transfer(url, tmp, limit = 64L * 1024 * 1024, video = preview, playback = playback)
                                    check(tmp.renameTo(saved))
                                }
                                finished.send(index to playback)
                            }
                        }
                        if (pending == 0) break
                        val (index, playback) = finished.receive()
                        done = index
                        pending--
                        val saved = File(pieces, done.toString())
                        val part = parts[done]
                        // Serialize shared key lookup and acknowledgement, not the media transfers.
                        if (part.s("key").isNotEmpty()) {
                            val url = resolve(part.s("key")).toString()
                            val dest = File(saved.path + ".key")
                            val cached = keys[url]
                            if (cached == null) {
                                transfer(url, dest, 16, video = preview, playback = playback)
                                keys[url] = dest
                            } else dest.writeBytes(cached.readBytes())
                        }
                        preview.bytes += saved.length()
                        preview.cachedParts[resolve(part.s("url")).toString()] = saved
                    }
                }
                check(preview.segments == parts.size)
                ensureActive()
                preview.finalizing = true
                request("merge", "id" to target.name, "plan" to plan, "preview" to true)
            } finally {
                for (i in parts.indices) {
                    File(pieces, "$i.key").delete()
                    File(pieces, "$i.key.resume").delete()
                }
            }
            return@withContext
        }
        throw UserFailure(message(R.string.too_many_nested_playlists))
    }
