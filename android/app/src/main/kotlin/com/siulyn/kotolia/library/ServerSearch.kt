package com.siulyn.kotolia.library

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.*
import kotlinx.coroutines.*

/** What one server knows about a query. */
internal class ServerMatches(val server: MediaServer) {
    var items by mutableStateOf(emptyList<RowData>())
    var searching by mutableStateOf(true)
    /** The server holds more than could be looked through in a moment. */
    var partial by mutableStateOf(false)
    var failure by mutableIntStateOf(0)
    var whole by mutableStateOf(false)
}

/** Every server is asked at once and answers in its own time. */
@Composable
internal fun rememberServerSearch(servers: List<MediaServer>, term: String): List<ServerMatches> {
    val found = remember(servers) { servers.map(::ServerMatches) }
    LaunchedEffect(found, term) {
        if (term.isEmpty()) return@LaunchedEffect found.forEach { it.items = emptyList() }
        // Titles found for the previous letters stay until the new ones arrive.
        found.forEach { it.searching = true; it.whole = false }
        // Typing goes on. Only a pause is worth a question to every server.
        delay(350)
        found.forEach { matches ->
            launch {
                val reply = try { RemoteMedia.search(matches.server, term) }
                catch (e: CancellationException) { throw e }
                catch (e: Exception) { matches.failure = serverError(e); null }
                ensureActive()
                if (reply != null) matches.failure = 0
                matches.items = reply?.list("items").orEmpty()
                matches.partial = reply?.optBoolean("partial") == true
                matches.searching = false
            }
        }
    }
    return found
}

@Composable
internal fun SearchHeading(title: String, icon: ImageVector, modifier: Modifier = Modifier, searching: Boolean = false) {
    Row(modifier.fillMaxWidth().padding(top = 18.dp, bottom = 6.dp), verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Icon(icon, null, Modifier.size(20.dp), tint = MaterialTheme.colorScheme.primary)
        Text(title, Modifier.weight(1f, fill = false).semantics { heading() }, style = MaterialTheme.typography.titleLarge,
            maxLines = 1, overflow = TextOverflow.Ellipsis)
        if (searching) CircularProgressIndicator(Modifier.size(16.dp), strokeWidth = 2.dp)
    }
}

private const val glance = 6

/** One server's part of the search page. */
internal fun LazyListScope.serverResults(store: LibraryStore, matches: ServerMatches, open: (RowData) -> Unit) {
    val id = matches.server.id
    item("server-$id") { SearchHeading(matches.server.name, matches.server.type.icon, Modifier.animateItem(), matches.searching) }
    if (matches.failure != 0) item("failure-$id") { SearchNote(stringResource(matches.failure), Modifier.animateItem()) }
    else if (matches.items.isEmpty() && !matches.searching)
        item("none-$id") { SearchNote(stringResource(R.string.search_server_empty), Modifier.animateItem()) }
    // A share can name the same place twice, so the position is part of the key.
    items(if (matches.whole) matches.items.size else minOf(matches.items.size, glance),
        key = { id + it + matches.items[it].s("ID") + matches.items[it].s("Source") }) { index ->
        ServerMatch(store, matches.server, matches.items[index], Modifier.animateItem()) { open(matches.items[index]) }
    }
    if (matches.items.size > glance && !matches.whole) item("whole-$id") {
        TextButton({ matches.whole = true }) { Text(stringResource(R.string.search_show_all, matches.items.size)) }
    }
    if (matches.partial && !matches.searching) item("partial-$id") { SearchNote(stringResource(R.string.search_server_partial), Modifier.animateItem()) }
}

@Composable
private fun SearchNote(text: String, modifier: Modifier) =
    Text(text, modifier.padding(vertical = 8.dp), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)

@Composable
private fun ServerMatch(store: LibraryStore, server: MediaServer, item: RowData, modifier: Modifier, open: () -> Unit) {
    val folder = item.optBoolean("Folder")
    val file = if (server.isCatalog) null else item.fileTitle
    // Films say their year and length. Anything else says where it belongs.
    val detail = if (server.isCatalog && item.s("Type") != "episode") item.titleDetail else item.s("Detail").ifEmpty { item.titleDetail }
    Row(modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).clickable(onClick = open).padding(vertical = 7.dp).testTag("library.serverMatch"),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        Box((if (server.isCatalog) Modifier.size(50.dp, 75.dp) else Modifier.size(92.dp, 58.dp)).clip(RoundedCornerShape(12.dp))) {
            MiniCover(store, server, item)
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(file?.first ?: item.s("Title"), style = MaterialTheme.typography.titleSmall, maxLines = 2, overflow = TextOverflow.Ellipsis)
            if (detail.isNotEmpty()) Text(detail, style = MaterialTheme.typography.bodySmall, maxLines = 1,
                overflow = TextOverflow.StartEllipsis, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        if (folder) Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}
