package com.siulyn.kotolia.subtitles


/** Player samples are deliberately not observable UI state. */
internal class PlaybackClock {
    var position = 0L
        private set
    var duration = 0L
        private set
    private var lastSample: Long? = null
    private var recorded = false
    private var translation = ""
    private var lastPriority = 0L
    private var revision = 0L

    fun select(start: Long, length: Long) {
        recorded = false
        lastSample = null
        position = start
        duration = length
    }

    fun recordOnce(): Boolean {
        if (recorded) return false
        recorded = true
        return true
    }

    fun captionPosition(offset: Long) = (position - offset).coerceAtLeast(0L)

    fun sample(ms: Long, length: Long, now: Long): Boolean {
        val seek = isCaptionSeek(position, ms, now - (lastSample ?: now))
        lastSample = now
        position = ms.coerceAtLeast(0L)
        duration = length
        return seek
    }

    fun follow(session: String, at: Long): Pair<String, Long> {
        translation = session
        lastPriority = at
        return session to at
    }

    fun stopFollowing() { translation = "" }

    data class Priority(val session: String, val revision: Long)

    fun priority(position: Long, seek: Boolean): Priority? {
        if (translation.isEmpty()) return null
        if (!seek && position >= lastPriority && position - lastPriority < 250) return null
        lastPriority = position
        return Priority(translation, ++revision)
    }
}
