package com.siulyn.kotolia.core


/** Publish view and timing index together; parsing and index creation stay on the core client dispatcher. */
internal class SubtitleSnapshot(
    private val view: RowData = RowData(),
    private val digest: ByteArray? = null,
    previous: CueTimeline? = null,
) {
    // An empty timeline can be a completed read with no speech.
    val isLoaded = view.has("rows")
    val offsetMs = view.optLong("offset")
    val translatedCount get() = view.optLong("translated")
    val requiredCount get() = view.optLong("required")
    val recognizedMs get() = view.optLong("recognizedMs")
    val plannedMs get() = view.optLong("plannedMs")
    val runs by lazy { view.list("runs").map(::SubtitleRun) }
    val heardNothing get() = timeline.rows.isEmpty() && runs.firstOrNull { it.id == version.run }?.completedWatch == true
    val captionRanges get() = view.list("captionRanges")
    val webRanges get() = view.optJSONArray("captionRanges")
    val version = SubtitleVersion(view)
    val timeline = CueTimeline(view.list("rows"), previous)

    suspend fun read(core: CoreClient, op: String, vararg args: Pair<String, Any>): SubtitleSnapshot =
        core.changedStudio(op, digest, args) { result, identity ->
            SubtitleSnapshot(result, identity, timeline)
        } ?: this
}
