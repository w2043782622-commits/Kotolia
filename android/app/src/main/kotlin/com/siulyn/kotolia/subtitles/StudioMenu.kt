package com.siulyn.kotolia.subtitles

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.MoreHoriz
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.downloads.downloadVideo
import com.siulyn.kotolia.models.supportsTranslation
import com.siulyn.kotolia.shared.Confirm

@Composable
internal fun StudioMenu(
    store: LibraryStore, media: RowData, rows: List<RowData>, mode: String, setMode: (String) -> Unit, add: () -> Unit,
) {
    val view = store.studio
    val online = media.s("kind") == "online_stream"
    var open by remember { mutableStateOf(false) }
    var sheet by remember { mutableIntStateOf(0) }
    val files = rememberStudioFiles(store, media, mode)
    val close = { sheet = 0 }
    Box {
        IconButton({ open = true }, Modifier.testTag("subtitle.menu")) {
            Icon(Icons.Rounded.MoreHoriz, stringResource(R.string.subtitle_actions))
        }
        DropdownMenu(open, { open = false }) {
            if (online && store.media.none { it.s("id") == store.id }) {
                DropdownMenuItem({ Text(stringResource(R.string.save_media)) }, {
                    open = false
                    store.change("saveMedia", "id" to store.id)
                })
            }
            if (online) {
                val session = store.saving?.takeIf { it.source == media.s("url") }
                DropdownMenuItem(
                    { Text(when {
                        session == null -> stringResource(R.string.download)
                        session.completed -> stringResource(R.string.saved_to_library)
                        else -> stringResource(R.string.pause_download_percent, store.downloadPercent)
                    }) },
                    {
                        open = false
                        if (session == null) store.downloadVideo(media.s("url"), media.s("title"), store.playbackMs, play = true)
                        else session.worker?.cancel()
                    },
                    enabled = session?.finalizing != true && session?.completed != true,
                )
            }
            if (store.pictureCues.isNotEmpty()) DropdownMenuItem(
                { Text(stringResource(R.string.show_text_tracks)) }, { open = false; store.pictureCues = emptyList() })
            store.sourceTracks.forEachIndexed { index, track ->
                val label = if (track.optInt("picture") == 1) R.string.bitmap_track else R.string.video_track
                DropdownMenuItem({
                    Text(listOf(stringResource(label), track.s("language"), (index + 1).toString())
                        .filter { it.isNotEmpty() }.joinToString(" · "))
                }, { open = false; store.chooseTrack(track) }, enabled = store.canEditStudio)
            }
            val actions = buildList {
                if (rows.isNotEmpty()) {
                    add(R.string.subtitle_display)
                    add(R.string.adjust_timing)
                    add(R.string.switch_version)
                    add(R.string.export_subtitles)
                }
                add(R.string.import_srt)
                add(R.string.add_a_line)
                if (rows.isNotEmpty()) {
                    add(R.string.create_subtitles)
                    if (store.supportsTranslation) add(R.string.retranslate_all)
                    if (view.s("translation").isNotEmpty()) add(R.string.clear_translation)
                }
            }
            for (item in actions) DropdownMenuItem(
                text = {
                    Text(stringResource(if (item == R.string.create_subtitles) R.string.fresh_audio else item), color = if (item == R.string.clear_translation && store.canEditStudio)
                        MaterialTheme.colorScheme.error else LocalContentColor.current)
                },
                enabled = store.canEditStudio || item == R.string.subtitle_display || item == R.string.export_subtitles,
                onClick = {
                    open = false
                    when (item) {
                        R.string.import_srt -> files.load()
                        R.string.add_a_line -> add()
                        else -> sheet = item
                    }
                },
            )
        }
    }
    when (sheet) {
        0 -> Unit
        R.string.create_subtitles -> GenerationDialog(store, online, close)
        R.string.retranslate_all -> TranslationDialog(store, TranslationMode.All, close = close)
        R.string.switch_version -> VersionDialog(store, close)
        R.string.clear_translation -> {
            val versions = view.list("versions")
            val index = versions.indexOfFirst { it.s("id") == view.s("translation") }
            val version = versions.getOrNull(index) ?: return
            val translated = rows.filter { it.s("translation").isNotBlank() }
            Confirm(
                stringResource(R.string.clear_translation_title),
                stringResource(R.string.clear_translation_detail, versionName(store, version, versions.size - index),
                    translated.size, translated.count { it.optInt("edited", 1) == 1 }),
                stringResource(R.string.clear), close,
            ) { store.studioAction("clearTranslation") }
        }
        else -> AlertDialog(
            onDismissRequest = close,
            title = { Text(stringResource(sheet)) },
            text = {
                Column(Modifier.verticalScroll(rememberScrollState())) {
                    when (sheet) {
                        R.string.export_subtitles -> for (ext in listOf("srt", "ass"))
                            TextButton({ close(); files.save(ext) }) { Text(ext.uppercase()) }
                        R.string.subtitle_display -> for ((name, label) in subtitleDisplayOptions())
                            TextButton({ setMode(name); close() }) {
                                Text((if (name == mode) "✓  " else "") + label)
                            }
                        R.string.adjust_timing -> {
                            var offset by remember { mutableIntStateOf(view.optInt("offset")) }
                            Text(stringResource(R.string.time_offset, offset))
                            Row {
                                for (step in listOf(-100, 100)) TextButton({ offset += step }) {
                                    Text(stringResource(if (step < 0) R.string.earlier else R.string.later))
                                }
                            }
                            TextButton({ offset = 0 }) { Text(stringResource(R.string.reset)) }
                            Button({ store.studioAction("offset", "offset" to offset); close() }) {
                                Text(stringResource(R.string.apply))
                            }
                        }
                    }
                }
            },
            confirmButton = { TextButton(close) { Text(stringResource(R.string.close)) } },
        )
    }
}

@Composable
internal fun subtitleDisplayOptions() = linkedMapOf(
    "bilingual" to stringResource(R.string.bilingual), "original" to stringResource(R.string.original),
    "translation" to stringResource(R.string.translation), "hidden" to stringResource(R.string.off),
)
