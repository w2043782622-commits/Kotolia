package com.siulyn.kotolia.subtitles

import com.siulyn.kotolia.core.CoreClient
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.withContext

/** Position is already on the subtitle timeline. Capture the attempt before launching any I/O. */
internal fun PlaybackClock.syncCaptions(
    seek: Boolean, position: Long, attempt: WindowAttempt?, core: CoreClient,
    launch: (suspend () -> Unit) -> Job,
) {
    if (seek && attempt != null && attempt.interrupt(position)) {
        attempt.connection.getAndSet(null)?.let { active ->
            launch { withContext(Dispatchers.IO) { active.disconnect() } }
        }
        launch { core.request("interruptWindow", "session" to attempt.token) }
    }
    val priority = priority(position, seek) ?: return
    launch {
        core.request("translationPosition", "session" to priority.session,
            "position" to position, "revision" to priority.revision)
    }
}
