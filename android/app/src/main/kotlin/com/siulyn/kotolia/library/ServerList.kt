package com.siulyn.kotolia.library

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.shared.Group
import com.siulyn.kotolia.shared.PopMenu
import com.siulyn.kotolia.shared.PopMenuItem
import com.siulyn.kotolia.shared.SoftAlert
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/** Manage saved connections: see which respond, edit them or remove them. Titles are browsed in the library. */
@Composable
internal fun ServerList(store: LibraryStore, open: (MediaServer) -> Unit) {
    val accounts = remember(store) { MediaAccounts(store) }
    val scope = rememberCoroutineScope()
    var adding by remember { mutableStateOf(false) }
    var edit by remember { mutableStateOf<MediaServer?>(null) }
    var removing by remember { mutableStateOf<MediaServer?>(null) }
    val shelves = store.remote.shelves
    LaunchedEffect(Unit) { store.remote.refresh() }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 8.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp)) {
        if (shelves.isNotEmpty()) Group {
            shelves.forEachIndexed { index, shelf ->
                if (index > 0) HorizontalDivider(Modifier.padding(start = 64.dp, end = 16.dp), thickness = .5.dp,
                    color = MaterialTheme.colorScheme.outlineVariant.copy(.55f))
                key(shelf.server.id) {
                    ServerRow(shelf, { open(shelf.server) }, { store.remote.refresh(shelf.server.id) },
                        { edit = shelf.server }, { removing = shelf.server })
                }
            }
        }
        Group {
            Row(Modifier.fillMaxWidth().clickable { adding = true }.testTag("servers.add").padding(16.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                Icon(Icons.Rounded.Add, null, Modifier.padding(horizontal = 4.dp), tint = MaterialTheme.colorScheme.primary)
                Text(stringResource(R.string.server_add), color = MaterialTheme.colorScheme.primary, style = MaterialTheme.typography.titleMedium)
            }
        }
    }
    if (adding) AddServer(store, { adding = false }) { adding = false; open(it) }
    edit?.let { server ->
        ServerFrame(server.name, null, { edit = null }) {
            ServerEditor(server, true, accounts) { edit = null; store.remote.refresh() }
        }
    }
    removing?.let { server ->
        SoftAlert({ removing = null }, title = { Text(stringResource(R.string.nas_disconnect)) },
            text = { Text(server.name + "\n" + stringResource(R.string.nas_remove_note)) },
            confirmButton = { TextButton({
                removing = null
                scope.launch {
                    try {
                        accounts.remove(server.id)
                        if (store.libraryFolder == server.scope) store.libraryFolder = "all"
                        store.remote.refresh()
                    } catch (e: CancellationException) { throw e }
                    catch (e: Exception) { store.note = store.message(serverError(e)) }
                }
            }) { Text(stringResource(R.string.nas_disconnect), color = MaterialTheme.colorScheme.error) } },
            dismissButton = { TextButton({ removing = null }) { Text(stringResource(R.string.nas_cancel)) } })
    }
}

@Composable
private fun ServerRow(shelf: RemoteShelf, open: () -> Unit, retry: () -> Unit, edit: () -> Unit, remove: () -> Unit) {
    val colors = MaterialTheme.colorScheme
    val kind = shelf.server.type
    var menu by remember { mutableStateOf(false) }
    Row(Modifier.fillMaxWidth().clickable(onClick = open).padding(start = 12.dp, end = 4.dp, top = 10.dp, bottom = 10.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        ServerIcon(kind)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(shelf.server.name, style = MaterialTheme.typography.titleMedium, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (shelf.failure != 0) Text(stringResource(shelf.failure), color = colors.error, style = MaterialTheme.typography.bodySmall)
            else Text(if (kind.label == shelf.server.name) shelf.server.address else kind.label + "   " + shelf.server.address,
                color = colors.onSurfaceVariant, style = MaterialTheme.typography.bodySmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        if (shelf.loading && shelf.items.isEmpty()) CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
        Box {
            IconButton({ menu = true }) { Icon(Icons.Rounded.MoreHoriz, stringResource(R.string.more)) }
            PopMenu(menu, { menu = false }) {
                if (shelf.failure != 0) PopMenuItem({ Text(stringResource(R.string.nas_retry)) }, { menu = false; retry() })
                PopMenuItem({ Text(stringResource(R.string.nas_edit)) }, { menu = false; edit() })
                PopMenuItem({ Text(stringResource(R.string.nas_disconnect), color = colors.error) }, { menu = false; remove() })
            }
        }
    }
}
