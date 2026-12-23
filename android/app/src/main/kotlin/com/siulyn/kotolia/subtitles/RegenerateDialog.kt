package com.siulyn.kotolia.subtitles

import com.siulyn.kotolia.core.SubtitleSnapshot
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.*
import com.siulyn.kotolia.models.*
import com.siulyn.kotolia.shared.sizeText
import org.json.JSONArray
import com.siulyn.kotolia.shared.SoftAlert

/** Snapshot the source selection before a download, seek or language change. */
internal class CueRequest(snapshot: SubtitleSnapshot, row: SubtitleCue) {
    val start = (row.startMs + snapshot.offsetMs).coerceAtLeast(0)
    private val end = row.endMs + snapshot.offsetMs
    val selection = obj("cue" to row.id, "run" to snapshot.version.run,
        "translation" to snapshot.version.translation, "selectionGeneration" to snapshot.version.selectionGeneration)

    fun window(windows: List<RowData>): RowData? {
        val group = windows.filter { it.getLong("anchor") < end && it.getLong("end") > start }
        if (end <= start || group.isEmpty()) return null
        val parts = JSONArray()
        for ((index, window) in group.withIndex()) {
            for (part in window.list("parts")) {
                if (index > 0 && !part.has("sequence")) continue
                parts.put(part)
            }
        }
        return obj("anchor" to group.first().getLong("anchor"),
            "end" to group.last().getLong("end"), "parts" to parts)
    }
}

@Composable
internal fun RegenerateDialog(store: LibraryStore, row: SubtitleCue, online: Boolean, close: () -> Unit) {
    val cue = remember(row) { CueRequest(store.subtitleSnapshot, row) }
    val split = store.splitOverlap
    val translate = store.autoTranslateCurrent
    val missing = store.playbackRequirements(split) + if (translate) store.requirements(true, false) else emptyList()
    SoftAlert(
        onDismissRequest = close,
        title = { Text(stringResource(R.string.regenerate_line)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(row.text, maxLines = 3, overflow = TextOverflow.Ellipsis)
                Text(stringResource(R.string.regenerate_hint), style = MaterialTheme.typography.bodySmall)
                if (translate && store.cloud.enabled)
                    Text(stringResource(R.string.cloud_destination, store.cloud.profile?.name.orEmpty()))
                if (missing.isNotEmpty()) Text(stringResource(R.string.first_download_size, sizeText(missing.downloadBytes)))
            }
        },
        confirmButton = {
            TextButton({
                close()
                store.listen(CaptionStart(cue.start, translate, local = !online, cue = cue), missing,
                    RecognitionOptions(split = split))
            }, enabled = store.canEditStudio) {
                Text(stringResource(if (missing.isEmpty()) R.string.start else R.string.download_and_start))
            }
        },
        dismissButton = { TextButton(close) { Text(stringResource(R.string.cancel)) } },
    )
}
