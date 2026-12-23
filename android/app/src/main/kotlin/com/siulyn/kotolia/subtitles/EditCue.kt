package com.siulyn.kotolia.subtitles

import com.siulyn.kotolia.core.SubtitleCue
import com.siulyn.kotolia.core.SubtitleCommand
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.shared.SoftAlert
import com.siulyn.kotolia.shared.SoftCheck
import com.siulyn.kotolia.shared.SoftField

@Composable
internal fun EditCue(
    store: LibraryStore,
    cueId: Long?,
    rows: List<SubtitleCue>,
    position: Long,
    dismiss: () -> Unit,
) {
    val index = if (cueId == null) rows.size else rows.indexOfFirst { it.id == cueId }
    if (index < 0) {
        LaunchedEffect(Unit) { dismiss() }
        return
    }
    val row =
        remember(cueId) {
            rows.getOrNull(index)
                ?: SubtitleCue.draft(position)
        }
    var rename by remember { mutableStateOf(false) }
    var text by remember { mutableStateOf(row.text) }
    var translation by remember { mutableStateOf(row.translation) }
    var speaker by remember { mutableStateOf(row.speaker) }
    var start by remember { mutableStateOf(row.startMs.toString()) }
    var end by remember { mutableStateOf(row.endMs.toString()) }
    val lo = start.toLongOrNull() ?: -1L
    val hi = end.toLongOrNull() ?: -1L
    SoftAlert(
        onDismissRequest = dismiss,
        title = { Text(stringResource(R.string.edit_subtitle)) },
        text = {
            Column(
                Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                SoftField(text, { text = it }, label = { Text(stringResource(R.string.original)) })
                SoftField(translation, { translation = it }, label = { Text(stringResource(R.string.translation)) })
                if (row.text != text && translation.isNotBlank() && row.translation == translation)
                    Text(stringResource(R.string.edited_source_hint), style = MaterialTheme.typography.bodySmall)
                SoftField(speaker, { speaker = it }, label = { Text(stringResource(R.string.speaker)) })
                if (row.speaker.isNotEmpty())
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        SoftCheck(rename, { rename = it })
                        Text(stringResource(R.string.rename_this_speaker_throughout))
                    }
                if (index < rows.size && rows.size > 1)
                    TextButton({
                        val remaining = rows.filterIndexed { i, _ -> i != index }.map { it.savedCue() }
                        store.applySubtitle(SubtitleCommand.Save(remaining, store.subtitleSnapshot.offsetMs.toInt()))
                        dismiss()
                    }) {
                        Text(stringResource(R.string.remove_line), color = MaterialTheme.colorScheme.error)
                    }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    SoftField(
                        start,
                        { start = it },
                        Modifier.weight(1f),
                        label = { Text(stringResource(R.string.start_ms)) },
                    )
                    SoftField(
                        end,
                        { end = it },
                        Modifier.weight(1f),
                        label = { Text(stringResource(R.string.end_ms)) },
                    )
                }
            }
        },
        confirmButton = {
            TextButton(
                {
                    val updated = rows.map { existing ->
                        val renamed = if (rename && existing.speaker == row.speaker) speaker else null
                        existing.savedCue(renamed)
                    }.toMutableList()
                    val edit = row.editedCue(text, translation, speaker, lo, hi)
                    if (index == rows.size) updated.add(edit) else updated[index] = edit
                    store.applySubtitle(SubtitleCommand.Save(updated, store.subtitleSnapshot.offsetMs.toInt()))
                    dismiss()
                },
                enabled = store.canEditStudio && text.isNotBlank() && lo >= 0 && hi > lo,
            ) {
                Text(stringResource(R.string.save_new_version))
            }
        },
        dismissButton = { TextButton(dismiss) { Text(stringResource(R.string.cancel)) } },
    )
}
