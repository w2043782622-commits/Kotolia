package com.siulyn.kotolia.downloads

import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.checkForUser
import java.io.File
import kotlinx.coroutines.*
import kotlinx.coroutines.channels.Channel

/** Workers own separate files. Only the coordinator acknowledges completed ranges. */
internal suspend fun PlaybackDownload.fetchRanges(
    store: LibraryStore, file: File, length: Long, parallel: Boolean,
    fetch: suspend (Long, Int, File) -> Unit,
) = withContext(Dispatchers.IO) {
    val staging = File(file.path + ".blocks")
    if (parallel) check(staging.isDirectory || staging.mkdirs())
    val single = File(file.path + ".block")
    try {
        coroutineScope {
            val finished = Channel<Int>(16)
            var pending = 0
            var done = -1
            while (true) {
                val plan = next(store, done, parallel)
                bytes = plan.getLong("cached")
                val jobs = plan.getJSONArray("jobs")
                repeat(jobs.length()) { slot ->
                    val index = jobs.getInt(slot)
                    val playback = streaming || slot < plan.optInt("playbackCount")
                    pending++
                    launch {
                        val start = index * 1048576L
                        val count = minOf(length - start, 1048576L).toInt()
                        val chunk = if (parallel) File(staging, index.toString()) else single
                        if (!playback) store.playbackTraffic.yieldToPlayer(download = true)
                        budget.run(playback) { fetch(start, count, chunk) }
                        finished.send(index)
                    }
                }
                if (pending == 0) break
                done = finished.receive()
                pending--
            }
            checkForUser(bytes == length) { store.message(R.string.resume_incomplete_file) }
        }
    } finally {
        if (parallel) staging.deleteRecursively() else single.delete()
    }
}
