package com.siulyn.kotolia.shared

import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.stringResource
import com.siulyn.kotolia.R
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.s

internal data class CollectionChoice(val id: String, val title: String, val icon: ImageVector)

@Composable
internal fun FolderActions(rename: () -> Unit, remove: () -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box {
        IconButton({ open = true }) { Icon(Icons.Rounded.MoreHoriz, stringResource(R.string.folder_options)) }
        PopMenu(open, { open = false }) {
            PopMenuItem({ Text(stringResource(R.string.rename)) }, { open = false; rename() })
            PopMenuItem(
                { Text(stringResource(R.string.delete_folder), color = MaterialTheme.colorScheme.error) },
                { open = false; remove() },
            )
        }
    }
}

@Composable
internal fun EditFolder(folder: RowData, newTitle: String, close: () -> Unit, save: (String) -> Unit) {
    var name by rememberSaveable(folder.s("id")) { mutableStateOf(folder.s("title")) }
    SoftAlert(
        onDismissRequest = close,
        title = { Text(if (folder.s("id").isEmpty()) newTitle else stringResource(R.string.rename)) },
        text = {
            SoftField(
                name, { if (it.length <= 40) name = it }, singleLine = true,
                label = { Text(stringResource(R.string.folder_name)) },
            )
        },
        confirmButton = {
            TextButton({
                save(name.trim())
                close()
            }, enabled = name.isNotBlank()) { Text(stringResource(R.string.save)) }
        },
        dismissButton = { TextButton(close) { Text(stringResource(R.string.cancel)) } },
    )
}
