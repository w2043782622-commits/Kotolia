package com.siulyn.kotolia.browser

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.shared.PopMenu
import com.siulyn.kotolia.shared.PopMenuItem
import com.siulyn.kotolia.shared.SoftAlert

/** Paths are display labels only. A title can contain a slash or repeat in another branch. */
internal class BookmarkTree(folders: List<RowData>) {
    private val children = folders.groupBy { it.s("parent") }
    private val byId = folders.associateBy { it.s("id") }

    fun folder(id: String?) = id?.let { byId[it] }
    fun childrenOf(parent: String?) = children[parent.orEmpty()].orEmpty()

    fun destinations(excluding: String?): List<RowData> {
        val result = mutableListOf<RowData>()
        val pending = ArrayDeque<RowData>()
        pending.addAll(childrenOf(null).asReversed())
        while (pending.isNotEmpty()) {
            val item = pending.removeLast()
            val id = item.s("id")
            if (id == excluding) continue
            result += item
            pending.addAll(childrenOf(id).asReversed())
        }
        return result
    }
}

@Composable
internal fun BookmarkFolderActions(rename: () -> Unit, move: (() -> Unit)?, remove: () -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box {
        IconButton({ open = true }) { Icon(Icons.Rounded.MoreHoriz, stringResource(R.string.folder_options)) }
        PopMenu(open, { open = false }) {
            PopMenuItem({ Text(stringResource(R.string.rename)) }, { open = false; rename() })
            if (move != null) PopMenuItem(
                { Text(stringResource(R.string.move_to_folder)) }, { open = false; move() },
            )
            PopMenuItem(
                { Text(stringResource(R.string.delete_folder), color = MaterialTheme.colorScheme.error) },
                { open = false; remove() },
            )
        }
    }
}

@Composable
internal fun BookmarkDestinationPicker(
    destinations: List<RowData>, current: String?, close: () -> Unit, choose: (String) -> Unit,
) {
    SoftAlert(
        onDismissRequest = close,
        title = { Text(stringResource(if (current == null) R.string.bookmark_in else R.string.move_to_folder)) },
        text = {
            LazyColumn {
                item { Destination("", stringResource(R.string.bookmark_root), current, choose) }
                items(destinations, key = { it.s("id") }) { item ->
                    Destination(item.s("id"), item.s("path").ifEmpty { item.s("title") }, current, choose)
                }
            }
        },
        confirmButton = { TextButton(close) { Text(stringResource(R.string.cancel)) } },
    )
}

@Composable
private fun Destination(id: String, title: String, current: String?, choose: (String) -> Unit) {
    Row(
        Modifier.fillMaxWidth().heightIn(min = 48.dp).clickable(enabled = id != current) { choose(id) }
            .padding(vertical = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(if (id.isEmpty()) Icons.Rounded.Bookmarks else Icons.Rounded.Folder, null,
            tint = MaterialTheme.colorScheme.primary)
        Text(title, Modifier.weight(1f))
        if (id == current) Icon(Icons.Rounded.Check, stringResource(R.string.current))
    }
}
