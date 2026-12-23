package com.siulyn.kotolia.shared

import com.siulyn.kotolia.core.LibraryAccess
import com.siulyn.kotolia.core.CoreCommand
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.res.stringResource
import com.siulyn.kotolia.R
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.s

@Composable
internal fun RenameDialog(store: LibraryAccess, item: RowData, bookmark: Boolean, close: () -> Unit) {
    var name by remember(item.s("id")) { mutableStateOf(item.s("title")) }
    SoftAlert(onDismissRequest = close, title = { Text(stringResource(R.string.rename)) },
        text = { SoftField(name, { name = it }, singleLine = true) },
        confirmButton = {
            TextButton({
                store.change(if (bookmark) CoreCommand.Bookmarks.rename(item.s("id"), name.trim())
                    else CoreCommand.renameMedia(item.s("id"), name.trim()))
                close()
            }, enabled = name.isNotBlank() && name.toByteArray().size <= 4096) { Text(stringResource(R.string.save)) }
        },
        dismissButton = { TextButton(close) { Text(stringResource(R.string.cancel)) } })
}
