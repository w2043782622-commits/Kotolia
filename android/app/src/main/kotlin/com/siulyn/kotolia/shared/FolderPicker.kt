package com.siulyn.kotolia.shared

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.obj
import com.siulyn.kotolia.core.s

@Composable
internal fun FolderPicker(folders: List<RowData>, current: String?, close: () -> Unit, choose: (String) -> Unit) {
    SoftAlert(
        onDismissRequest = close,
        title = { Text(if (current == null) stringResource(R.string.bookmark_in) else stringResource(R.string.move_to_folder)) },
        text = {
            val unfiled = stringResource(R.string.unfiled)
            LazyColumn {
                items(listOf(obj("id" to "", "title" to unfiled)) + folders) { folder ->
                    val id = folder.s("id")
                    Row(Modifier.fillMaxWidth().clickable { choose(id) }.padding(vertical = 14.dp)) {
                        Text(folder.s("title"), Modifier.weight(1f))
                        if (id == current) Icon(Icons.Rounded.Check, stringResource(R.string.current))
                    }
                }
            }
        },
        confirmButton = { TextButton(close) { Text(stringResource(R.string.cancel)) } }
    )
}
