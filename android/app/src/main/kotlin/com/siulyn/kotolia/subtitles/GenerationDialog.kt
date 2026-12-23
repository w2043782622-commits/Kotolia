package com.siulyn.kotolia.subtitles

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.models.*
import com.siulyn.kotolia.shared.sizeText
import com.siulyn.kotolia.shared.SoftAlert

@Composable
internal fun GenerationDialog(
    store: LibraryStore, online: Boolean, close: () -> Unit, resume: Boolean = false,
    importFile: (() -> Unit)? = null, onStart: () -> Unit = {},
) {
    val bilingual = store.autoTranslateCurrent
    val split = store.captionSplit(resume)
    val missing = (if (online || resume) store.playbackRequirements(split) else store.requirements(false, split, split)) +
        if (bilingual) store.requirements(true, false) else emptyList()
    fun start() {
        close()
        onStart()
        if (resume || online) {
            val style = store.studio.currentVersion?.s("prompt_style")?.ifBlank { null } ?: store.preferredStyle
            store.listen(store.playbackMs, bilingual, missing, local = !online, foreignOnly = true, style = style,
                fresh = !resume && store.studio.s("run").isNotEmpty())
        } else store.infer(false)
    }
    if (missing.isEmpty() && importFile == null) {
        LaunchedEffect(Unit) { start() }
        return
    }
    SoftAlert(
        onDismissRequest = close,
        title = {
            Text(stringResource(when {
                importFile != null -> R.string.create_subtitles
                resume -> R.string.resume_subtitles
                online -> R.string.online_subtitles
                else -> R.string.create_subtitles
            }))
        },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                if (importFile != null) Text(stringResource(
                    if (store.studio.heardNothing) R.string.silent_video_hint else R.string.generate_missing_subtitles))
                if (online) Text(stringResource(R.string.online_data_hint))
                if (missing.isNotEmpty()) Text(stringResource(R.string.first_download_size, sizeText(missing.downloadBytes)))
                if (bilingual && store.cloud.enabled)
                    Text(stringResource(R.string.cloud_destination, store.cloud.profile?.name.orEmpty()),
                        style = MaterialTheme.typography.bodySmall)
                if (importFile != null) TextButton({ close(); importFile() }, enabled = store.canEditStudio, contentPadding = PaddingValues(vertical = 8.dp)) {
                    Text(stringResource(R.string.import_srt))
                }
            }
        },
        confirmButton = {
            TextButton(::start, enabled = store.canEditStudio) {
                Text(stringResource(if (missing.isEmpty()) R.string.start else R.string.download_and_start))
            }
        },
        dismissButton = { TextButton(close) { Text(stringResource(R.string.cancel)) } },
    )
}
