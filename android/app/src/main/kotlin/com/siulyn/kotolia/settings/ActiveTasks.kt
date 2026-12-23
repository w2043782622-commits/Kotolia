package com.siulyn.kotolia.settings

import com.siulyn.kotolia.app.LibraryStore
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.shared.Group
import com.siulyn.kotolia.subtitles.rememberStopCaptions
import com.siulyn.kotolia.shared.SoftProgress

/** Mirror ongoing work here, without drawing controls over unrelated screens. */
/** Subtitle and model work. Video downloads have their own page. */
@Composable
internal fun ActiveTasks(store: LibraryStore) {
    if (!store.taskRunning) return
    Group {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(stringResource(R.string.task_progress), style = MaterialTheme.typography.titleMedium)
            val pack = store.packDownload?.takeUnless { it.paused }
            val label = if (store.stopping) stringResource(R.string.stopping_task)
            else if (pack != null && !pack.verifying)
                stringResource(R.string.model_progress, (pack.fraction * 100).toInt()) else store.taskLabel
            TaskRow(label, pack?.fraction?.toFloat() ?: store.progress, pack != null,
                !store.stopping && pack?.verifying != true, rememberStopCaptions(store))
        }
    }
}

@Composable
private fun TaskRow(label: String, fraction: Float, pause: Boolean, enabled: Boolean, action: () -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(label, style = MaterialTheme.typography.bodyMedium)
            if (fraction > 0) SoftProgress(
                progress = { fraction.coerceIn(0f, 1f) }, modifier = Modifier.fillMaxWidth())
            else SoftProgress(Modifier.fillMaxWidth())
        }
        TextButton(action, enabled = enabled) {
            Text(stringResource(if (pause) R.string.pause else R.string.stop))
        }
    }
}
