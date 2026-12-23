package com.siulyn.kotolia.subtitles

import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.res.stringResource
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s
import java.util.Locale

/** Where the lines come from: a track inside the video, speech recognised here, or a file. */
internal data class SubtitleSource(val name: String, val selected: Boolean, val track: RowData?, val run: String?)

internal enum class SourceKind { Track, Picture, Generated, Other }

internal val RowData.trackKey get() = if (has("index")) optInt("index").toString() else s("language")

/** Tracks of the video come first in their own order, then everything made or added here, newest first. */
internal fun subtitleSources(
    studio: RowData, tracks: List<RowData>, picture: String?, name: (SourceKind, String) -> String,
): List<SubtitleSource> {
    val runs = studio.list("runs")
    val texts = tracks.filter { it.optInt("picture") == 0 }
    fun RowData.isTrack() = s("name") == "Video subtitles"
    // Runs saved before the track was recorded can only be told apart when there is one of them.
    fun RowData.belongsTo(track: RowData) = isTrack() && if (s("track").isEmpty()) texts.size == 1 else s("track") == track.trackKey
    val current = if (picture == null) studio.s("run") else ""
    val sources = tracks.map { track ->
        val drawn = track.optInt("picture") == 1
        val saved = if (drawn) emptyList() else runs.filter { it.belongsTo(track) }
        SubtitleSource(name(if (drawn) SourceKind.Picture else SourceKind.Track, track.s("language")),
            if (drawn) picture == track.trackKey else saved.any { it.s("id") == current }, track,
            (saved.find { it.s("id") == current } ?: saved.firstOrNull())?.s("id"))
    } + runs.filter { run -> texts.none { run.belongsTo(it) } }.map { run ->
        val made = run.s("name")
        val kind = when {
            run.isTrack() -> SourceKind.Track
            made == "Edited manually" || made == "Imported subtitles" -> SourceKind.Other
            else -> SourceKind.Generated
        }
        SubtitleSource(name(kind, if (run.isTrack()) "" else made), run.s("id") == current, null, run.s("id"))
    }
    // Number the ones that would read the same.
    val counts = sources.groupingBy { it.name }.eachCount()
    val seen = HashMap<String, Int>()
    return sources.map { source ->
        if (counts.getValue(source.name) == 1) source
        else source.copy(name = source.name + " · " + seen.merge(source.name, 1, Int::plus))
    }
}

@Composable
internal fun subtitleSources(store: LibraryStore): List<SubtitleSource> {
    val locale = LocalConfiguration.current.locales[0] ?: Locale.ENGLISH
    val track = stringResource(R.string.video_track)
    val drawn = stringResource(R.string.bitmap_track)
    val generated = stringResource(R.string.local_asr)
    return subtitleSources(store.studio, store.sourceTracks, store.pictureTrack.takeIf { store.pictureCues.isNotEmpty() }) { kind, detail ->
        fun language() = if (detail.isEmpty()) "" else Locale.forLanguageTag(detail).getDisplayLanguage(locale)
        when (kind) {
            SourceKind.Track -> listOf(track, language())
            SourceKind.Picture -> listOf(drawn, language())
            SourceKind.Generated -> listOf(generated, store.coreLabel(detail))
            SourceKind.Other -> listOf(store.coreLabel(detail))
        }.filter { it.isNotEmpty() }.joinToString(" · ")
    }
}

internal fun LibraryStore.choose(source: SubtitleSource) {
    if (source.selected) return
    if (source.run != null) studioAction("studio", "run" to source.run)
    else if (source.track != null) chooseTrack(source.track)
}
