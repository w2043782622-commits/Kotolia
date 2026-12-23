package com.siulyn.kotolia.downloads

import android.os.SystemClock
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive

/** Expire stale samples and allow progress on players with a short buffer cap. */
internal class PlaybackTraffic {
    @Volatile private var until = 0L
    @Volatile private var permitCaptionsUntil = 0L
    @Volatile private var feedingPlayer = false

    val lowBuffer get() = SystemClock.elapsedRealtime() < until

    fun update(low: Boolean, feedingPlayer: Boolean = false) {
        this.feedingPlayer = feedingPlayer
        until = if (low) SystemClock.elapsedRealtime() + 1800 else 0L
    }

    suspend fun yieldToPlayer(download: Boolean = false) {
        val now = SystemClock.elapsedRealtime()
        currentCoroutineContext().ensureActive()
        if (!download && now < permitCaptionsUntil) return
        val deadline = now + 4000
        while (SystemClock.elapsedRealtime() < minOf(until, deadline)) {
            if (download && feedingPlayer) break
            delay(150)
        }
        if (!download && SystemClock.elapsedRealtime() >= deadline) permitCaptionsUntil = deadline + 1000
        currentCoroutineContext().ensureActive()
    }
}
