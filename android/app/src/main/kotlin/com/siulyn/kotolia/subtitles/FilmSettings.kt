package com.siulyn.kotolia.subtitles

import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.res.stringResource
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore

@Composable
internal fun rememberStopCaptions(store: LibraryStore): () -> Unit {
    var prompt by remember(store.id, store.generating, store.captionActive) { mutableStateOf(false) }
    if (prompt) AlertDialog(onDismissRequest = { prompt = false },
        title = { Text(stringResource(R.string.stop_generation)) },
        confirmButton = {
            TextButton({ prompt = false; store.cancel() }) { Text(stringResource(R.string.stop)) }
        },
        dismissButton = { TextButton({ prompt = false }) { Text(stringResource(R.string.cancel)) } })
    return {
        if (store.generating && store.captionActive && !store.downloadingPack) prompt = true
        else store.cancel()
    }
}
