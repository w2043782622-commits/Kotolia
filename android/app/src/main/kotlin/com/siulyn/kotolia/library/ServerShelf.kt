package com.siulyn.kotolia.library

import androidx.compose.foundation.*
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.*
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.*
import com.siulyn.kotolia.shared.SectionHeader
import com.siulyn.kotolia.shared.pressScale
import kotlinx.coroutines.*

/** One server's titles on the library's front page. */
@Composable
internal fun RemoteRail(store: LibraryStore, shelf: RemoteShelf, all: () -> Unit, open: (RowData) -> Unit) {
    val colors = MaterialTheme.colorScheme
    Column(Modifier.padding(bottom = 14.dp)) {
        SectionHeader(shelf.server.name, action = all)
        if (shelf.failure != 0) ShelfFailure(shelf.failure) { store.remote.refresh(shelf.server.id) }
        else if (shelf.items.isEmpty() && !shelf.loading) Text(stringResource(R.string.network_storage_empty),
            Modifier.padding(horizontal = 20.dp), color = colors.onSurfaceVariant)
        else PosterRow(store, shelf.server, shelf.items, open)
    }
}

/** Without titles yet, empty frames hold the place. */
@Composable
private fun PosterRow(store: LibraryStore, server: MediaServer, titles: List<RowData>, open: (RowData) -> Unit) {
    LazyRow(contentPadding = PaddingValues(horizontal = 20.dp), horizontalArrangement = Arrangement.spacedBy(10.dp),
        userScrollEnabled = titles.isNotEmpty()) {
        if (titles.isEmpty()) items(4) {
            Box(Modifier.width(if (server.isCatalog) 116.dp else 172.dp).aspectRatio(if (server.isCatalog) 2f / 3f else 1.6f)
                .background(MaterialTheme.colorScheme.surface.copy(.6f), RoundedCornerShape(14.dp)))
        } else items(titles, key = { it.s("ID") + it.s("Source") }) { item ->
            Box(Modifier.width(if (item.s("Poster").isEmpty()) 172.dp else 116.dp)) { ServerPoster(store, server, item) { open(item) } }
        }
    }
}

/** A media server's front page: one row of posters for each of its libraries. */
internal fun LazyGridScope.remoteLibraries(store: LibraryStore, shelf: RemoteShelf, reload: () -> Unit,
                                          index: () -> Unit, open: (RowData) -> Unit) {
    val whole: LazyGridItemSpanScope.() -> GridItemSpan = { GridItemSpan(maxLineSpan) }
    val many = shelf.libraries.size >= manyLibraries
    if (many) item("categories", span = whole) { CategoryDeck(store, shelf, index) { open(it.folder) } }
    // The index already leads to every library, so only a few of them also get a row.
    (if (many) shelf.libraries.take(4) else shelf.libraries).forEachIndexed { row, library ->
        val titles = library.titles
        if (titles?.isEmpty() == true) return@forEachIndexed
        item("library-" + library.folder.s("ID"), span = whole) {
            LaunchedEffect(library) { library.open() }
            val scope = rememberCoroutineScope()
            Column(Modifier.padding(bottom = 14.dp)) {
                Row(Modifier.padding(end = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                    SectionHeader(library.folder.s("Title"), Modifier.weight(1f)) { open(library.folder) }
                    if (row == 0) IconButton(reload, enabled = !shelf.loading) { Icon(Icons.Rounded.Refresh, stringResource(R.string.nas_reload)) }
                }
                if (library.failure != 0 && titles == null) ShelfFailure(library.failure) { scope.launch { library.open() } }
                else PosterRow(store, shelf.server, titles.orEmpty().take(18), open)
            }
        }
    }
}

@Composable
private fun ShelfFailure(message: Int, retry: () -> Unit) {
    val colors = MaterialTheme.colorScheme
    Row(Modifier.padding(horizontal = 20.dp).fillMaxWidth()
        .background(colors.surface.copy(.8f), RoundedCornerShape(16.dp)).padding(start = 16.dp, end = 6.dp, top = 6.dp, bottom = 6.dp),
        verticalAlignment = Alignment.CenterVertically) {
        Text(stringResource(message), Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium, color = colors.onSurfaceVariant)
        TextButton(retry) { Text(stringResource(R.string.nas_retry)) }
    }
}

/** Below the libraries, everything on the server keeps coming for as long as one scrolls. */
internal fun LazyGridScope.remoteWall(store: LibraryStore, server: MediaServer, wall: RemoteWall, posters: Int, films: Int, open: (RowData) -> Unit) {
    val whole: LazyGridItemSpanScope.() -> GridItemSpan = { GridItemSpan(maxLineSpan) }
    val rows = wall.rows
    item("wall-heading", span = whole) { SectionHeader(stringResource(R.string.server_all_titles), Modifier.padding(top = 6.dp)) }
    items(rows.size, key = { "wall-" + rows[it].s("ID") + rows[it].s("Source") }, span = { GridItemSpan(films) }) { index ->
        // Start reading a few rows early, so scrolling does not run into the end.
        if (index == rows.size - posters * 3) LaunchedEffect(rows.size) { wall.more() }
        Box(Modifier.shelfInsets(index, posters, gap = 10.dp)) { ServerPoster(store, server, rows[index], wide = false) { open(rows[index]) } }
    }
    if (!wall.ended) item("wall-more", span = whole) {
        val scope = rememberCoroutineScope()
        LaunchedEffect(rows.size) { wall.more() }
        Column(Modifier.fillMaxWidth().padding(20.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            if (wall.failure == 0) CircularProgressIndicator() else {
                Text(stringResource(wall.failure))
                TextButton({ scope.launch { wall.more() } }) { Text(stringResource(R.string.nas_retry)) }
            }
        }
    }
}

/** The heading of a share's front page. */
internal fun LazyGridScope.shareHeading(level: FolderLevel) {
    item("remote-heading", span = { GridItemSpan(maxLineSpan) }) {
        val scope = rememberCoroutineScope()
        Row(Modifier.fillMaxWidth().padding(start = 20.dp, end = 8.dp, bottom = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(level.title, Modifier.weight(1f).semantics { heading() }, style = MaterialTheme.typography.titleLarge,
                maxLines = 1, overflow = TextOverflow.Ellipsis)
            IconButton({ scope.launch { level.reload() } }, enabled = !level.loading) { Icon(Icons.Rounded.Refresh, stringResource(R.string.nas_reload)) }
        }
    }
}

/** What a folder holds, with a search field once there is enough to look through. */
internal fun LazyGridScope.folderTitles(store: LibraryStore, folder: FolderLevel, posters: Int, films: Int, open: (RowData) -> Unit) {
    val whole: LazyGridItemSpanScope.() -> GridItemSpan = { GridItemSpan(maxLineSpan) }
    if (folder.rows.size > 8 || folder.query.isNotEmpty()) item("remote-search", span = whole) {
        TextField(folder.query, { folder.query = it }, Modifier.fillMaxWidth().padding(horizontal = 20.dp).padding(bottom = 14.dp),
            shape = CircleShape, singleLine = true, leadingIcon = { Icon(Icons.Rounded.Search, null) },
            placeholder = { Text(stringResource(R.string.nas_search)) },
            colors = TextFieldDefaults.colors(
                focusedContainerColor = MaterialTheme.colorScheme.surface, unfocusedContainerColor = MaterialTheme.colorScheme.surface,
                focusedIndicatorColor = androidx.compose.ui.graphics.Color.Transparent,
                unfocusedIndicatorColor = androidx.compose.ui.graphics.Color.Transparent))
    }
    // Posters stand three abreast. Folders and plain files are wide, so names stay readable.
    val rows = folder.visible
    val portrait = rows.isNotEmpty() && rows.all { it.s("Poster").isNotEmpty() } && !(folder.trail.isEmpty() && rows.all { it.optBoolean("Folder") })
    val columns = if (portrait) posters else films
    items(rows.size, key = { "remote-" + rows[it].s("ID") + rows[it].s("Source") + it },
        span = { GridItemSpan(if (portrait) films else posters) }) { index ->
        val item = rows[index]
        Box(Modifier.shelfInsets(index, columns, gap = 10.dp)) {
            ServerPoster(store, folder.server, item, wide = !portrait, known = folder.trail.map { it.s("Title") }) { open(item) }
        }
    }
    item("remote-status", span = whole) {
        val scope = rememberCoroutineScope()
        Column(Modifier.fillMaxWidth().padding(20.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            when {
                // Titles that are only being checked again need no notice.
                folder.loading && (rows.isEmpty() || folder.more) -> CircularProgressIndicator()
                folder.failure != 0 -> {
                    Text(stringResource(folder.failure))
                    TextButton({ scope.launch { if (folder.rows.isEmpty()) folder.reload() else folder.more() } }) { Text(stringResource(R.string.nas_retry)) }
                }
                folder.more -> {
                    // Reached by scrolling, so the next page follows without another tap.
                    if (folder.query.isEmpty()) LaunchedEffect(folder.rows.size) { folder.more() }
                    TextButton({ scope.launch { folder.more() } }) { Text(stringResource(R.string.nas_more)) }
                }
                rows.isEmpty() && !folder.loading -> Text(stringResource(R.string.network_storage_empty), color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

@Composable
internal fun rememberPoster(server: MediaServer, id: String): android.graphics.Bitmap? {
    val image by produceState(RemoteMedia.cachedPoster(server, id), server.id, id) {
        // A busy server can refuse one of many pictures asked for at once, so ask again a little later.
        for (wait in listOf(0L, 600L, 2500L)) {
            if (id.isEmpty() || value != null) break
            delay(wait)
            value = try { RemoteMedia.poster(server, id) }
            catch (e: CancellationException) { throw e }
            catch (_: Exception) { null }
        }
    }
    return image
}

@Composable
private fun ServerPoster(store: LibraryStore, server: MediaServer, item: RowData, wide: Boolean = item.s("Poster").isEmpty(),
                         known: List<String> = emptyList(), click: () -> Unit) {
    val folder = item.optBoolean("Folder")
    val press = remember { MutableInteractionSource() }
    val file = if (server.isCatalog) null else item.fileTitle
    // The path above already names the show, so its episodes need not repeat it.
    val detail = item.titleDetail.split("  ·  ").filterNot { it in known }.joinToString("  ·  ").ifEmpty { file?.second.orEmpty() }
    val watched = store.media.find { it.s("url") == item.s("Source") && item.s("Source").isNotEmpty() }
        ?.let { if (it.optLong("duration") > 0) it.optLong("position").toFloat() / it.optLong("duration") else 0f } ?: 0f
    Column(Modifier.pressScale(press).clickable(press, null, onClick = click)) {
        Box(Modifier.fillMaxWidth().aspectRatio(if (wide) 1.6f else 2f / 3f).clip(RoundedCornerShape(14.dp))) {
            if (folder && item.s("Poster").isEmpty()) FolderCover(store, server, item, press) else MiniCover(store, server, item)
            if (watched > 0f) WatchedBar(watched.coerceAtMost(1f), Modifier.align(Alignment.BottomCenter).padding(8.dp))
        }
        Text(file?.first ?: item.s("Title"), Modifier.padding(top = 8.dp, start = 2.dp), style = MaterialTheme.typography.titleSmall,
            maxLines = 1, overflow = TextOverflow.Ellipsis)
        if (detail.isNotEmpty()) Text(detail, Modifier.padding(top = 2.dp, start = 2.dp),
            style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
            maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}
