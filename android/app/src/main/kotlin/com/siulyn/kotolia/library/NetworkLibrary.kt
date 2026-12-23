package com.siulyn.kotolia.library

import com.siulyn.kotolia.core.Settings
import com.siulyn.kotolia.core.get
import com.siulyn.kotolia.core.set
import androidx.core.content.edit
import android.content.ContentResolver
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import kotlinx.coroutines.*
import com.siulyn.kotolia.shared.SoftSheet

private data class NetworkEntry(val uri: Uri, val title: String, val folder: Boolean)

// The scoped document provider owns SMB/WebDAV credentials and reconnection.
private fun ContentResolver.children(tree: Uri, directory: Uri): List<NetworkEntry> {
    val folder = DocumentsContract.buildChildDocumentsUriUsingTree(tree, DocumentsContract.getDocumentId(directory))
    val columns = arrayOf(Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE)
    return checkNotNull(query(folder, columns, null, null, null)).use { cursor ->
        buildList {
            while (cursor.moveToNext()) {
                val name = cursor.getString(1) ?: continue
                val type = cursor.getString(2).orEmpty()
                val child = type == Document.MIME_TYPE_DIR
                if (!child && !type.startsWith("video/") &&
                    name.substringAfterLast('.').lowercase() !in setOf("mp4", "mov", "m4v", "mkv", "webm")) continue
                add(NetworkEntry(DocumentsContract.buildDocumentUriUsingTree(tree, cursor.getString(0)), name, child))
            }
        }.sortedWith(compareByDescending<NetworkEntry> { it.folder }.thenBy { it.title.lowercase() })
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun ProviderFolder(store: LibraryStore, close: () -> Unit) {
    val resolver = store.app.contentResolver
    var tree by remember { mutableStateOf(store.prefs[Settings.networkFolder]?.let(Uri::parse)) }
    var path by remember(tree) { mutableStateOf(emptyList<Uri>()) }
    var failed by remember(tree, path) { mutableStateOf(false) }
    var entries by remember(tree, path) { mutableStateOf<List<NetworkEntry>?>(null) }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { uri ->
        if (uri != null) try {
            resolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            store.prefs.edit { this[Settings.networkFolder] = uri.toString() }
            tree = uri
            path = emptyList()
            failed = false
            entries = null
        } catch (_: SecurityException) {
            store.note = store.message(R.string.network_storage_failed)
        }
    }
    LaunchedEffect(tree, path, entries == null) {
        val root = tree ?: return@LaunchedEffect
        if (entries != null) return@LaunchedEffect
        try {
            val dir = path.lastOrNull() ?: DocumentsContract.buildDocumentUriUsingTree(root, DocumentsContract.getTreeDocumentId(root))
            entries = withContext(Dispatchers.IO) { resolver.children(root, dir) }
        } catch (e: CancellationException) { throw e }
        catch (_: Exception) { failed = true }
    }
    SoftSheet(onDismissRequest = close, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)) {
        LazyColumn(Modifier.fillMaxWidth(), contentPadding = PaddingValues(horizontal = 20.dp, vertical = 12.dp)) {
            item {
                Text(stringResource(R.string.network_storage), style = MaterialTheme.typography.titleLarge)
                Text(stringResource(R.string.network_storage_hint), Modifier.padding(vertical = 8.dp))
                Button({ picker.launch(tree) }) { Text(stringResource(R.string.network_storage_pick)) }
                if (path.isNotEmpty()) TextButton({ path = path.dropLast(1) }) { Text(stringResource(R.string.network_storage_up)) }
                when {
                    failed -> Text(stringResource(R.string.network_storage_failed))
                    tree != null && entries == null -> CircularProgressIndicator()
                    entries?.isEmpty() == true -> Text(stringResource(R.string.network_storage_empty))
                }
            }
            items(entries.orEmpty(), key = { it.uri.toString() }) { entry ->
                TextButton({
                    if (entry.folder) path = path + entry.uri
                    else { close(); store.importVideo(entry.uri) }
                }, Modifier.fillMaxWidth()) {
                    Icon(if (entry.folder) Icons.Rounded.Folder else Icons.Rounded.VideoFile, null)
                    Text(entry.title, Modifier.weight(1f).padding(start = 12.dp))
                }
            }
        }
    }
}
