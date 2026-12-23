package com.siulyn.kotolia.downloads

import android.os.SystemClock
import androidx.compose.runtime.*
import com.siulyn.kotolia.core.list
import java.io.File
import java.util.UUID
import kotlinx.coroutines.*
import org.json.JSONObject

internal class PlaybackDownload(
    val source: String, val title: String, val position: Long, val key: String,
) {
    var requestedStart = 0L
        private set
    private var opening = false
    private enum class Phase { Queued, Transferring, Finalizing, Completed }
    private enum class Purpose { Preview, Promoted, Save }
    private enum class Transport { Seekable, Plain, Live }

    private var phase by mutableStateOf(Phase.Transferring)
    @Volatile private var purpose = Purpose.Save
    private var transport by mutableStateOf(Transport.Seekable)
    val queued get() = phase == Phase.Queued
    val completed get() = phase == Phase.Completed
    // A retained completed preview must still hide pause and play actions.
    val finalizing get() = phase == Phase.Finalizing || completed
    val occupiesSlot get() = phase == Phase.Transferring || phase == Phase.Finalizing
    val plainTransfer get() = transport == Transport.Plain
    val live get() = transport == Transport.Live
    // The native session keeps its original wait mode even after promotion.
    val onDemand get() = purpose != Purpose.Save
    val promoted get() = purpose == Purpose.Promoted
    val streaming get() = purpose == Purpose.Preview

    fun preparePreview() {
        check(phase == Phase.Transferring && purpose == Purpose.Save)
        purpose = Purpose.Preview
    }

    fun promote() {
        check(streaming)
        purpose = Purpose.Promoted
    }

    fun enqueue() {
        check(phase == Phase.Transferring && !onDemand)
        phase = Phase.Queued
    }

    fun admit() {
        check(queued)
        phase = Phase.Transferring
        admission.complete(Unit)
    }

    fun markLive() { transport = Transport.Live }

    fun beginFinalization() {
        // HLS starts finalization before merging. Direct downloads enter at the file move.
        if (phase == Phase.Transferring) phase = Phase.Finalizing
    }

    fun complete() {
        check(phase == Phase.Finalizing)
        phase = Phase.Completed
    }

    val admission = CompletableDeferred<Unit>()
    val budget = DownloadBudget()
    val token = UUID.randomUUID().toString()
    val cachedParts = java.util.concurrent.ConcurrentHashMap<String, File>()
    @Volatile var captionManifest: String? = null
    @Volatile var rangeValidator = ""
    var mediaId = ""
    fun startingPlayback(runtime: DownloadRuntime) =
        streaming || (!plainTransfer && endpoint.isEmpty() &&
            (runtime.pendingPlayback == token || runtime.cacheToken == token))

    var registerSave: (suspend () -> Unit)? = null
    var endpoint by mutableStateOf("")
    var bytes by mutableLongStateOf(0L)
    var total by mutableLongStateOf(0L)
    var downloaded by mutableStateOf<List<JSONObject>>(emptyList())
    var segments by mutableIntStateOf(0)
    var count by mutableIntStateOf(0)
    var speed by mutableLongStateOf(0L)
    val percent get() = when {
        completed -> 100
        count > 0 -> segments * 100 / count
        total > 0 -> (bytes * 100 / total).toInt().coerceIn(0, 100)
        else -> 0
    }
    var worker: Job? = null
    val received = java.util.concurrent.atomic.AtomicLong()

    suspend fun measure() {
        var time = SystemClock.elapsedRealtime()
        var previous = 0L
        while (true) {
            delay(1000)
            val now = SystemClock.elapsedRealtime()
            val current = received.get()
            speed = (current - previous) * 1000 / (now - time).coerceAtLeast(1)
            previous = current
            time = now
        }
    }

    suspend fun begin(runtime: DownloadRuntime, vararg args: Pair<String, Any>) {
        val url = runtime.open(this, *args)
        withContext(Dispatchers.Main) {
            endpoint = url
            runtime.attachPreview(this@PlaybackDownload)
            if (runtime.pendingPlayback == token) requestPlay(runtime, requestedStart)
        }
    }

    fun requestPlay(runtime: DownloadRuntime, start: Long) {
        runtime.pendingPlayback = token
        requestedStart = start
        if (plainTransfer) {
            runtime.pendingPlayback = null
            runtime.playWhenDownloaded()
            return
        }
        // Opening a player must never fail the transfer or block its producer.
        if (endpoint.isEmpty() || opening) return
        opening = true
        runtime.launch {
            try { runtime.show(this@PlaybackDownload) } finally { opening = false }
        }
    }

    suspend fun next(runtime: DownloadRuntime, done: Int = -1, parallel: Boolean = false): JSONObject {
        var finished = done
        while (true) {
            currentCoroutineContext().ensureActive()
            val save = promoted
            if (save && registerSave != null) {
                withContext(Dispatchers.Main) { registerSave?.invoke() }
                registerSave = null
            }
            val plan = runtime.next(this, finished, save, parallel)
            if (plan.has("downloaded")) downloaded = plan.list("downloaded")
            if (!plan.optBoolean("idle")) return plan
            finished = -1
            yield()
        }
    }

    suspend fun switchToPlain(runtime: DownloadRuntime) {
        withContext(Dispatchers.Main) {
            transport = Transport.Plain
            runtime.finishCacheWait(token)
            if (promoted) {
                registerSave?.invoke()
                registerSave = null
            }
            if (runtime.pendingPlayback == token) requestPlay(runtime, requestedStart)
        }
    }
}
