package com.siulyn.kotolia.subtitles

import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.res.stringResource
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.shared.SoftAlert

/** Finished lines stay and the rest can go on later, so stopping is only a pause. Live sound cannot be heard again. */
internal val LibraryStore.captionsCanRest: Boolean
    get() = downloadingPack || !generating || captions.coverage != null

@Composable
internal fun rememberStopCaptions(store: LibraryStore): () -> Unit {
    var prompt by remember(store.id, store.generating, store.captionActive) { mutableStateOf(false) }
    if (prompt) SoftAlert(onDismissRequest = { prompt = false },
        title = { Text(stringResource(R.string.stop_generation)) },
        confirmButton = {
            TextButton({ prompt = false; store.cancel() }) { Text(stringResource(R.string.stop)) }
        },
        dismissButton = { TextButton({ prompt = false }) { Text(stringResource(R.string.cancel)) } })
    return {
        if (store.captionActive && !store.captionsCanRest) prompt = true
        else store.cancel()
    }
}
