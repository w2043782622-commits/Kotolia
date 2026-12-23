package com.siulyn.kotolia.subtitles

import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive

/** A task may still publish source rows while translation warms up. */
internal class CaptionPollPolicy(private var waiting: Boolean) {
    private var checks = 0
    private var cloudCount: Int? = null

    fun delayMs(active: Boolean, rows: Int) = when {
        waiting && active -> 60L
        rows > 400 -> 1200L
        else -> 500L
    }

    fun shouldRead(listening: Boolean, inferring: Boolean, firstTranslation: Boolean): Boolean {
        if (!waiting || (!listening && !inferring)) return true
        waiting = !firstTranslation
        checks++
        return !waiting || (listening && checks % 8 == 0)
    }

    fun changed(translated: Int?): Boolean {
        if (translated != null && translated == cloudCount) return false
        cloudCount = translated
        return true
    }
}

internal suspend fun CaptionHost.pollCaptionTask(translating: Boolean) {
    val policy = CaptionPollPolicy(translating)
    while (currentCoroutineContext().isActive) {
        delay(policy.delayMs(captionTask.inferring || listening, timeline.rows.size))
        val attempt = captionTask.attempt
        val s = request("status")
        if (attempt !== captionTask.attempt || attempt?.interrupted == true) continue
        if (s.optBoolean("running")) {
            progress = s.optInt("percent") / 100f
            if (captionActive) {
                captions.status = s
                val end = s.optLong("readyWindowEnd")
                if (end > 0) attempt?.confirm(end)
            }
        }
        if (!policy.shouldRead(listening, captionTask.inferring, s.optBoolean("firstTranslation"))) continue
        if ((listening || captionTask.inferring) && captionActive && !studioUpdating) {
            val translated = if (listening) null else captions.cloud?.translated
            if (policy.changed(translated)) refreshSubtitles(id)
        }
    }
}
