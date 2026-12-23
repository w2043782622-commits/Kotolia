package com.siulyn.kotolia.core

/** Read-only view of a selection. Keep the original record for platform and subtitle fields. */
internal class MediaRecord(val row: RowData) {
    val title get() = row.s("title")
    val position get() = row.optLong("position")
    val duration get() = row.optLong("duration")
    val playedOrder get() = row.optLong("playedOrder")
    val hidden get() = row.optInt("hidden") == 1
    val path get() = row.s("path")
    val reference get() = row.s("reference")
    val linked get() = reference.isNotEmpty()
    val linkedSize get() = row.getLong("size")
    val fingerprint get() = row.s("fingerprint")
    val downloadedAt get() = row.optLong("downloadedAt")
    val downloaded get() = row.s("kind") == "downloaded"
    val id get() = row.s("id")
    val url get() = row.s("url")
    val episode get() = row.optInt("episode")
    // The media query counts saved transcription runs, not embedded tracks.
    val subtitleVersionCount get() = row.optInt("tracks")
    val hasSubtitleVersions get() = subtitleVersionCount > 0
    val isWaitingForCache get() = cacheToken.isNotEmpty()
    val cacheToken get() = row.s("waitingForCache")
    val preview get() = row.s("preview")
    val stream get() = row.s("kind") == "online_stream"
    val live get() = row.optBoolean("webLive")
    val browserMedia get() = row.optBoolean("browserMedia")
    val webCaptionSource get() = row.s("webCaptionSource")
    val inlineCaptions get() = webCaptionSource.isNotEmpty()
    val playbackUrl get() = preview.ifEmpty { url }

    private fun updating(change: RowData.() -> Unit) = MediaRecord(RowData(row.toString()).apply(change))

    fun waitingFor(token: String) = updating { put("waitingForCache", token) }

    fun withPreview(endpoint: String, live: Boolean) = updating {
        put("preview", endpoint)
        remove("waitingForCache")
        // A growing HLS event can expose a finite duration in the web player.
        if (live && inlineCaptions) put("webLive", true)
    }

    fun forPlayer(positionMs: Long? = null, endpoint: String = "") = updating {
        if (positionMs != null) put("position", positionMs)
        remove("webCaptionSource")
        if (endpoint.isNotEmpty()) {
            put("preview", endpoint)
            remove("waitingForCache")
        }
    }

    companion object {
        fun history(rows: List<RowData>) = rows.map(::MediaRecord)
            .filter { it.playedOrder > 0 }.sortedByDescending { it.playedOrder }
    }

    fun usesPreview(endpoint: String) = endpoint.isNotEmpty() && preview == endpoint

    fun finishingWait(token: String): MediaRecord? {
        if (cacheToken != token) return null
        return updating { remove("waitingForCache") }
    }

    fun detachingPreview(endpoint: String, position: Long): MediaRecord? {
        if (!usesPreview(endpoint)) return null
        return updating { put("position", position); remove("preview") }
    }

    val supportsPreview get() = stream && !browserMedia && !(live && inlineCaptions)

    fun continuesTimeline(current: MediaRecord?, captionsActive: Boolean): Boolean {
        if (id.isEmpty() || current == null || current.id != id) return false
        if (live || current.live || inlineCaptions || current.browserMedia) return false
        return current.inlineCaptions || current.stream || captionsActive
    }
}
