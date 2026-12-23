package com.siulyn.kotolia.subtitles

import com.siulyn.kotolia.core.CoreCommand
import com.siulyn.kotolia.core.SubtitleCue
import com.siulyn.kotolia.core.MediaRecord
import com.siulyn.kotolia.core.SubtitleCommand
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
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.downloads.downloadVideo
import com.siulyn.kotolia.models.supportsTranslation
import com.siulyn.kotolia.shared.Confirm
import com.siulyn.kotolia.shared.PopMenu
import com.siulyn.kotolia.shared.PopMenuDivider
import com.siulyn.kotolia.shared.PopMenuItem
import com.siulyn.kotolia.shared.SoftAlert

@Composable
internal fun StudioMenu(
    store: LibraryStore, media: MediaRecord, rows: List<SubtitleCue>, mode: String, setMode: (String) -> Unit, add: () -> Unit,
) {
    val snapshot = store.subtitleSnapshot
    val online = media.stream
    var open by remember { mutableStateOf(false) }
    var sheet by remember { mutableIntStateOf(0) }
    val files = rememberStudioFiles(store, media, mode)
    val close = { sheet = 0 }
    Box {
        IconButton({ open = true }, Modifier.testTag("subtitle.menu")) {
            Icon(Icons.Rounded.MoreHoriz, stringResource(R.string.subtitle_actions))
        }
        PopMenu(open, { open = false }) {
            if (online && store.media.none { it.s("id") == store.id }) {
                PopMenuItem({ Text(stringResource(R.string.save_media)) }, {
                    open = false
                    store.change(CoreCommand.saveMedia(store.id))
                })
            }
            if (online) {
                val session = store.saving?.takeIf { it.source == media.url }
                PopMenuItem(
                    { Text(when {
                        session == null -> stringResource(R.string.download)
                        session.completed -> stringResource(R.string.saved_to_library)
                        else -> stringResource(R.string.pause_download_percent, store.downloadPercent)
                    }) },
                    {
                        open = false
                        if (session == null) store.downloadVideo(media.url, media.title, store.playbackMs, play = true)
                        else session.worker?.cancel()
                    },
                    enabled = session?.finalizing != true && session?.completed != true,
                )
            }
            val written = rows.isNotEmpty()
            // Looks first, then the translation, then the text itself, and leaving with a copy last.
            val groups = listOf(
                buildList { if (written) add(R.string.subtitle_display) },
                buildList {
                    if (written && store.supportsTranslation) add(R.string.retranslate_all)
                    if (written && snapshot.version.translation.isNotEmpty()) add(R.string.clear_translation)
                },
                buildList {
                    add(R.string.import_srt)
                    add(R.string.add_a_line)
                    if (written) add(R.string.create_subtitles)
                    if (written || store.sourceTracks.isNotEmpty() || snapshot.runs.isNotEmpty()) add(R.string.switch_version)
                    if (written) add(R.string.adjust_timing)
                },
                buildList { if (written) add(R.string.export_subtitles) },
            ).filter { it.isNotEmpty() }
            groups.forEachIndexed { index, actions ->
                if (index > 0 || online) PopMenuDivider()
                for (item in actions) PopMenuItem(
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
    }
    when (sheet) {
        0 -> Unit
        R.string.create_subtitles -> GenerationDialog(store, online, close)
        R.string.retranslate_all -> TranslationDialog(store, TranslationMode.All, close = close)
        R.string.switch_version -> VersionDialog(store, close)
        R.string.clear_translation -> {
            val versions = snapshot.version.translations
            val index = versions.indexOfFirst { it.id == snapshot.version.translation }
            val version = versions.getOrNull(index) ?: return
            val translated = rows.filter { it.translation.isNotBlank() }
            Confirm(
                stringResource(R.string.clear_translation_title),
                stringResource(R.string.clear_translation_detail, versionName(store, version, versions.size - index),
                    translated.size, translated.count { it.edited }),
                stringResource(R.string.clear), close,
            ) { store.applySubtitle(SubtitleCommand.ClearTranslation) }
        }
        else -> SoftAlert(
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
                            var offset by remember { mutableIntStateOf(snapshot.offsetMs.toInt()) }
                            Text(stringResource(R.string.time_offset, offset))
                            Row {
                                for (step in listOf(-100, 100)) TextButton({ offset += step }) {
                                    Text(stringResource(if (step < 0) R.string.earlier else R.string.later))
                                }
                            }
                            TextButton({ offset = 0 }) { Text(stringResource(R.string.reset)) }
                            Button({ store.applySubtitle(SubtitleCommand.Offset(offset)); close() }) {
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
