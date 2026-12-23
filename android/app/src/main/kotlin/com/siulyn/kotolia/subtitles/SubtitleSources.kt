package com.siulyn.kotolia.subtitles

import com.siulyn.kotolia.core.SubtitleSnapshot
import com.siulyn.kotolia.core.SubtitleRun
import com.siulyn.kotolia.core.SubtitleTrack
import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.res.stringResource
import com.siulyn.kotolia.R
import java.util.Locale

/** Where the lines come from: a track inside the video, speech recognised here, or a file. */
internal data class SubtitleSource(val name: String, val selected: Boolean, val track: SubtitleTrack?, val run: String?)

internal enum class SourceKind { Track, Picture, Generated, Other }

/** Tracks of the video come first in their own order, then everything made or added here, newest first. */
internal fun subtitleSources(
    snapshot: SubtitleSnapshot, tracks: List<SubtitleTrack>, picture: String?, name: (SourceKind, String) -> String,
): List<SubtitleSource> {
    val runs = snapshot.runs
    val texts = tracks.filter { !it.picture }
    // Runs saved before the track was recorded can only be told apart when there is one of them.
    fun SubtitleRun.belongsTo(track: SubtitleTrack) = fromTrack && if (trackKey.isEmpty()) texts.size == 1 else trackKey == track.key
    val current = if (picture == null) snapshot.version.run else ""
    val sources = tracks.map { track ->
        val drawn = track.picture
        val saved = if (drawn) emptyList() else runs.filter { it.belongsTo(track) }
        SubtitleSource(name(if (drawn) SourceKind.Picture else SourceKind.Track, track.language),
            if (drawn) picture == track.key else saved.any { it.id == current }, track,
            (saved.find { it.id == current } ?: saved.firstOrNull())?.id)
    } + runs.filter { run -> texts.none { run.belongsTo(it) } }.map { run ->
        val made = run.name
        val kind = when {
            run.fromTrack -> SourceKind.Track
            made == "Edited manually" || made == "Imported subtitles" -> SourceKind.Other
            else -> SourceKind.Generated
        }
        SubtitleSource(name(kind, if (run.fromTrack) "" else made), run.id == current, null, run.id)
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
internal fun subtitleSources(store: CaptionHost): List<SubtitleSource> {
    val locale = LocalConfiguration.current.locales[0] ?: Locale.ENGLISH
    val track = stringResource(R.string.video_track)
    val drawn = stringResource(R.string.bitmap_track)
    val generated = stringResource(R.string.local_asr)
    return subtitleSources(store.subtitleSnapshot, store.sourceTracks, store.pictureTrack.takeIf { store.pictureCues.isNotEmpty() }) { kind, detail ->
        fun language() = if (detail.isEmpty()) "" else Locale.forLanguageTag(detail).getDisplayLanguage(locale)
        when (kind) {
            SourceKind.Track -> listOf(track, language())
            SourceKind.Picture -> listOf(drawn, language())
            SourceKind.Generated -> listOf(generated, store.coreLabel(detail))
            SourceKind.Other -> listOf(store.coreLabel(detail))
        }.filter { it.isNotEmpty() }.joinToString(" · ")
    }
}

internal fun CaptionHost.choose(source: SubtitleSource) {
    if (source.selected) return
    if (source.run != null) selectSubtitleVersion(source.run)
    else if (source.track != null) chooseTrack(source.track)
}
