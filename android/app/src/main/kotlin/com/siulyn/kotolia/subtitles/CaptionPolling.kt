package com.siulyn.kotolia.subtitles

import com.siulyn.kotolia.app.LibraryStore
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive

internal suspend fun LibraryStore.pollCaptionTask(translating: Boolean, inferring: () -> Boolean) {
    var waiting = translating
    var checks = 0
    var cloudCount: Int? = null
    while (currentCoroutineContext().isActive) {
        delay(if (waiting && (inferring() || listening)) 60L else if (timeline.rows.size > 400) 1200L else 500L)
        val s = request("status")
        if (s.optBoolean("running")) {
            progress = s.optInt("percent") / 100f
            if (captionActive) {
                captions.status = s
                val end = s.optLong("readyWindowEnd")
                if (end > 0) onWindowReady?.invoke(end)
            }
        }
        if (waiting && (inferring() || listening)) {
            waiting = !s.optBoolean("firstTranslation")
            // Keep showing live source captions while the GPU initializes.
            checks++
            if (waiting && (!listening || checks % 8 != 0)) continue
        }
        if ((listening || inferring()) && captionActive && !studioUpdating) {
            val translated = if (listening) null else captions.cloud?.translated
            if (translated == null || cloudCount != translated) {
                refreshSubtitles(id)
                cloudCount = translated
            }
        }
    }
}
