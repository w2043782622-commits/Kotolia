package com.siulyn.kotolia.library

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.shared.FullDialog
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.*
import kotlinx.coroutines.*

internal enum class ServerKind(val label: String, val example: String, val icon: ImageVector) {
    SMB("SMB 2/3","smb://192.168.1.10/Movies", Icons.Rounded.Storage),
    WEBDAV("WebDAV","https://nas.example.org/dav/", Icons.Rounded.Cloud),
    SFTP("SFTP","sftp://nas.local:22/Movies", Icons.Rounded.Lock),
    NFS("NFS","nfs://192.168.1.10/volume1/video", Icons.Rounded.Dns),
    JELLYFIN("Jellyfin","http://192.168.1.10:8096", Icons.Rounded.PlayCircle),
    EMBY("Emby","http://192.168.1.10:8096/emby", Icons.Rounded.VideoLibrary),
    PLEX("Plex","http://192.168.1.10:32400", Icons.Rounded.Theaters),
    DLNA("DLNA / UPnP","http://192.168.1.10:8200/rootDesc.xml", Icons.Rounded.Tv),
}

internal val MediaServer.type get() = ServerKind.valueOf(kind.uppercase())

/** One badge per kind of server, the same wherever it is added or listed. */
@Composable
internal fun ServerIcon(kind: ServerKind) {
    val accent = MaterialTheme.colorScheme.primary
    Box(Modifier.size(40.dp).background(accent.copy(.1f), CircleShape), contentAlignment = Alignment.Center) {
        Icon(kind.icon, null, Modifier.size(21.dp), tint = accent)
    }
}

/** Full-screen frame shared by the pages that add and edit a connection. */
@Composable
internal fun ServerFrame(title: String, back: (() -> Unit)?, close: () -> Unit, content: @Composable () -> Unit) {
    FullDialog(back ?: close) {
        Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
            BackHandler { (back ?: close)() }
            Column(Modifier.fillMaxSize().safeDrawingPadding().imePadding().widthIn(max = 960.dp)) {
                Row(Modifier.fillMaxWidth().padding(horizontal = 6.dp, vertical = 4.dp),
                    verticalAlignment = Alignment.CenterVertically) {
                    if (back == null) Spacer(Modifier.width(10.dp))
                    else IconButton(back) { Icon(Icons.AutoMirrored.Rounded.ArrowBack, stringResource(R.string.back)) }
                    Text(title, Modifier.weight(1f), style = MaterialTheme.typography.titleLarge, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    IconButton(close) { Icon(Icons.Rounded.Close, stringResource(R.string.nas_close)) }
                }
                content()
            }
        }
    }
}

@Composable
private fun ServerOption(icon: ImageVector, title: String, busy: Boolean = false, click: () -> Unit) {
    val accent = MaterialTheme.colorScheme.primary
    Row(Modifier.fillMaxWidth().clickable(enabled = !busy, onClick = click).heightIn(min = 54.dp).padding(horizontal = 16.dp),
        verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(22.dp), contentAlignment = Alignment.Center) {
            if (busy) CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp) else Icon(icon, null, tint = accent)
        }
        Text(title, Modifier.padding(start = 14.dp), color = accent, style = MaterialTheme.typography.bodyLarge)
    }
}

/** Choose a kind of server and sign in. Existing connections are managed in [ServerList]. */
@Composable
internal fun AddServer(store: LibraryStore, close: () -> Unit, open: (MediaServer) -> Unit) {
    val accounts = remember(store) { MediaAccounts(store) }
    val scope = rememberCoroutineScope()
    var edit by remember { mutableStateOf<MediaServer?>(null) }
    var provider by remember { mutableStateOf(false) }
    var devices by remember { mutableStateOf<List<RowData>>(emptyList()) }
    var finding by remember { mutableStateOf(false) }
    var status by remember { mutableIntStateOf(0) }
    val editing = edit
    ServerFrame(editing?.let { it.type.label } ?: stringResource(R.string.server_add),
        if (editing == null) null else ({ edit = null }), close) {
        if (editing != null) ServerEditor(editing, false, accounts) { saved ->
            store.remote.refresh()
            // A new connection goes straight to its titles.
            open(saved.firstOrNull { it.id == editing.id } ?: editing)
        } else LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(16.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)) {
            item {
                Text(stringResource(R.string.nas_intro),
                    color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodyLarge)
            }
            ServerKind.entries.chunked(4).forEachIndexed { index, kinds ->
                item { Text(stringResource(if (index == 0) R.string.nas_files else R.string.nas_libraries),
                    style = MaterialTheme.typography.titleMedium) }
                items(kinds.chunked(2)) { pair ->
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        for (kind in pair) {
                            Surface(onClick = { edit = MediaServer(kind = kind.name.lowercase(), name = "", address = "") },
                                color = MaterialTheme.colorScheme.surface, shape = RoundedCornerShape(16.dp),
                                modifier = Modifier.weight(1f).testTag("server." + kind.name.lowercase())) {
                                Row(Modifier.heightIn(min = 56.dp).padding(12.dp), verticalAlignment = Alignment.CenterVertically) {
                                    ServerIcon(kind)
                                    Text(kind.label, Modifier.padding(start = 10.dp), style = MaterialTheme.typography.labelLarge)
                                }
                            }
                        }
                    }
                }
            }
            item {
                Surface(Modifier.padding(top = 6.dp), color = MaterialTheme.colorScheme.surface, shape = RoundedCornerShape(16.dp)) {
                    Column {
                        ServerOption(Icons.Rounded.Wifi, stringResource(R.string.nas_find), finding) {
                            finding = true
                            status = 0
                            scope.launch {
                                try {
                                    devices = RemoteMedia.discover(store)
                                    if (devices.isEmpty()) status = R.string.nas_none
                                } catch (e: CancellationException) { throw e }
                                catch (_: Exception) { status = R.string.nas_none }
                                finally { finding = false }
                            }
                        }
                        if (status != 0) Text(stringResource(status), Modifier.padding(start = 52.dp, end = 16.dp, bottom = 12.dp),
                            color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodySmall)
                        devices.forEach { device ->
                            ServerOption(Icons.Rounded.Tv, device.s("Title")) {
                                edit = MediaServer(kind = "dlna", name = device.s("Title"), address = device.s("ID"))
                            }
                        }
                        HorizontalDivider(Modifier.padding(start = 52.dp), color = MaterialTheme.colorScheme.outlineVariant.copy(.5f))
                        ServerOption(Icons.Rounded.Folder, stringResource(R.string.network_storage_pick)) { provider = true }
                    }
                }
            }
        }
    }
    if (provider) ProviderFolder(store) { provider = false; close() }
}
