package com.siulyn.kotolia.subtitles

import com.siulyn.kotolia.core.CoreCommand
import com.siulyn.kotolia.core.MediaRecord
import com.siulyn.kotolia.core.SubtitleCommand
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.platform.LocalContext
import com.siulyn.kotolia.R
import com.siulyn.kotolia.core.UserFailure
import com.siulyn.kotolia.core.checkForUser
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.s
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

internal class StudioFiles(val load: () -> Unit, val save: (String) -> Unit)

@Composable
internal fun rememberStudioFiles(store: LibraryStore, media: MediaRecord, mode: String): StudioFiles {
    val resolver = LocalContext.current.contentResolver
    val id = media.id
    val load = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) store.launch {
            val text = withContext(Dispatchers.IO) {
                resolver.openInputStream(uri)?.bufferedReader()?.use { reader ->
                    val result = StringBuilder()
                    val chars = CharArray(8192)
                    while (true) {
                        val count = reader.read(chars)
                        if (count < 0) break
                        result.append(chars, 0, count)
                        checkForUser(result.length < 16000000) { store.message(R.string.subtitle_file_is_too_large) }
                    }
                    result.toString()
                } ?: throw UserFailure(store.message(R.string.unable_to_read_subtitles))
            }
            if (store.id == id) store.applySubtitle(SubtitleCommand.Import(text))
        }
    }
    // Freeze the displayed version and track before leaving for the system picker.
    var format by rememberSaveable { mutableStateOf("srt") }
    var run by rememberSaveable { mutableStateOf("") }
    var translation by rememberSaveable { mutableStateOf("") }
    var track by rememberSaveable { mutableStateOf("") }
    val save = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("text/plain")) { uri ->
        if (uri != null) store.launch {
            val result = store.request(CoreCommand.Subtitles.export(id, format, track, store.target, run, translation))
            withContext(Dispatchers.IO) {
                resolver.openOutputStream(uri, "wt")?.use {
                    it.write(result.s("content").toByteArray())
                } ?: throw UserFailure(store.message(R.string.unable_to_save))
            }
            store.note = store.message(R.string.subtitles_exported)
        }
    }
    return StudioFiles({ load.launch(arrayOf("*/*")) }) { ext ->
        format = ext
        run = store.subtitleVersion.run
        translation = store.subtitleVersion.translation
        track = if (mode == "original" || mode == "translation") mode else "bilingual"
        save.launch(media.title.substringBeforeLast('.') + "." + ext)
    }
}
