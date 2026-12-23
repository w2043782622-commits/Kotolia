package com.siulyn.kotolia.browser

import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.shared.*

internal enum class ExplorePage { Home, Bookmarks, History, Playback }

@Composable
internal fun Explore(store: LibraryStore) {
    var page by rememberSaveable { mutableStateOf(ExplorePage.Home) }
    val input = remember { mutableStateOf("") }
    val folder = rememberSaveable { mutableStateOf<String?>(null) }
    val open: (ExplorePage) -> Unit = { page = it }
    PageSlide(page, forward = { _, to -> to != ExplorePage.Home }) { shown ->
        ExplorePanes(
            address = { inline -> ExploreHome(store, input, inline, open) },
            showAddress = shown == ExplorePage.Home,
        ) {
            if (shown == ExplorePage.Home) Column(Modifier.verticalScroll(rememberScrollState()),
                horizontalAlignment = Alignment.CenterHorizontally) { HomeLinks(store) }
            else if (shown == ExplorePage.Playback) PlaybackHistory(store) { page = ExplorePage.Home }
            else ExploreCollection(store, shown, folder) { page = ExplorePage.Home }
        }
    }
}

@Composable
internal fun ExploreCollection(store: LibraryStore, page: ExplorePage, folder: MutableState<String?>, close: () -> Unit) {
    var filter by folder
    val scrollStates = rememberSaveableStateHolder()
    val entries = remember(store.state) { store.state.list("bookmarks") }
    val history = remember(store.state) { store.state.list("history") }
    val folders = remember(store.state) { store.state.list("bookmarkFolders") }
    val tree = remember(folders) { BookmarkTree(folders) }
    val selected = tree.folder(filter)
    val parent = tree.folder(selected?.s("parent"))
    val children = tree.childrenOf(filter)
    val destinations = remember(tree) { tree.destinations(null) }
    val moveTargets = remember(tree, filter) { if (selected == null) emptyList() else tree.destinations(filter) }
    val byUrl = remember(entries) { entries.associateBy { it.s("url") } }
    val counts = remember(entries) { entries.groupingBy { it.s("folder") }.eachCount() }
    val visible = remember(entries, filter) { entries.filter { it.s("folder") == filter.orEmpty() } }
    val browsingHistory = page == ExplorePage.History
    var editing by rememberSaveable { mutableStateOf<String?>(null) }
    var deleting by rememberSaveable { mutableStateOf(false) }
    var movingFolder by rememberSaveable { mutableStateOf(false) }
    var clearing by rememberSaveable { mutableStateOf(false) }
    var moving by rememberSaveable { mutableStateOf<String?>(null) }
    var saving by remember { mutableStateOf<RowData?>(null) }
    fun back() {
        if (filter != null) filter = parent?.s("id") else close()
    }
    fun save(entry: RowData, folder: String) {
        store.change("saveBookmark", "url" to entry.s("url"), "title" to entry.s("title"), "folder" to folder)
    }
    BackHandler { back() }
    Column(Modifier.widthIn(max = 740.dp).fillMaxSize().padding(horizontal = 16.dp)) {
        Row(Modifier.fillMaxWidth().padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            IconButton(::back) { Icon(Icons.AutoMirrored.Rounded.ArrowBack, stringResource(R.string.back)) }
            Column(Modifier.weight(1f)) {
                if (parent != null) Text(parent.s("path"), style = MaterialTheme.typography.labelMedium,
                    maxLines = 1, overflow = TextOverflow.StartEllipsis, color = MaterialTheme.colorScheme.onSurfaceVariant)
                Text(selected?.s("title") ?: stringResource(if (browsingHistory) R.string.recent_pages else R.string.bookmarks),
                    Modifier.semantics { heading() }, style = MaterialTheme.typography.titleLarge,
                    maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            if (browsingHistory) {
                if (history.isNotEmpty()) IconButton({ clearing = true }) {
                    Icon(Icons.Rounded.DeleteOutline, stringResource(R.string.clear_history))
                }
            } else {
                IconButton({ editing = "" }) {
                    Icon(Icons.Rounded.CreateNewFolder, stringResource(R.string.new_bookmark_folder))
                }
                if (selected != null) BookmarkFolderActions(
                    rename = { editing = filter },
                    move = if (parent != null || moveTargets.isNotEmpty()) ({ movingFolder = true }) else null,
                    remove = { deleting = true },
                )
            }
        }
        scrollStates.SaveableStateProvider(page.name + ":" + filter.orEmpty()) {
            LazyColumn(verticalArrangement = Arrangement.spacedBy(8.dp),
                contentPadding = PaddingValues(bottom = LocalDockInset.current + 18.dp)) {
                if (browsingHistory) {
                    if (history.isEmpty()) item { ExploreHint(R.string.history_empty) }
                    itemsIndexed(history) { index, row ->
                        val saved = byUrl[row.s("url")]
                        val visited = row.optLong("visited")
                        if (index == 0 || localDay(history[index - 1].optLong("visited")) != localDay(visited)) Text(dayLabel(visited),
                            Modifier.padding(start = 4.dp, top = if (index == 0) 4.dp else 18.dp, bottom = 10.dp).semantics { heading() },
                            style = MaterialTheme.typography.titleMedium)
                        SiteRow(store, row, saved, folders.isNotEmpty(), { moving = saved?.s("id") }) {
                            if (folders.isEmpty()) save(row, "") else saving = row
                        }
                    }
                } else {
                    items(children, key = { "folder-" + it.s("id") }) { child ->
                        val id = child.s("id")
                        Group {
                            Row(Modifier.fillMaxWidth().clickable { filter = id }.padding(16.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                                Icon(Icons.Rounded.Folder, null, tint = MaterialTheme.colorScheme.primary)
                                Text(child.s("title"), Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis)
                                Text(((counts[id] ?: 0) + tree.childrenOf(id).size).toString(),
                                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                                Icon(Icons.Rounded.ChevronRight, null)
                            }
                        }
                    }
                    if (selected == null && children.isNotEmpty() && visible.isNotEmpty()) item {
                        Text(stringResource(R.string.unfiled), Modifier.padding(top = 12.dp).semantics { heading() },
                            style = MaterialTheme.typography.titleMedium)
                    }
                    if (visible.isEmpty() && children.isEmpty()) item {
                        ExploreHint(if (entries.isEmpty()) R.string.bookmark_hint else R.string.no_bookmarks_here_yet)
                    }
                    items(visible, key = { it.s("id") }) { row ->
                        SiteRow(store, row, row, folders.isNotEmpty(), { moving = row.s("id") }, {})
                    }
                }
            }
        }
    }
    if (clearing) Confirm(stringResource(R.string.confirm_clear_history), stringResource(R.string.your_bookmarks_will_be_kept),
        stringResource(R.string.clear), { clearing = false }) {
        store.change("clearHistory")
    }
    saving?.let { row ->
        BookmarkDestinationPicker(destinations, null, { saving = null }) { id ->
            save(row, id)
            saving = null
        }
    }
    editing?.let { id ->
        val row = if (id.isEmpty()) RowData() else tree.folder(id)
        if (row != null) EditFolder(row, stringResource(R.string.new_bookmark_folder), { editing = null }) {
            if (id.isEmpty()) store.change("bookmarkFolder", "title" to it, "parent" to filter.orEmpty())
            else store.change("bookmarkFolder", "id" to id, "title" to it)
        }
    }
    if (movingFolder && selected != null) {
        BookmarkDestinationPicker(moveTargets, selected.s("parent"), { movingFolder = false }) { id ->
            movingFolder = false
            store.change("moveBookmarkFolder", "id" to selected.s("id"), "parent" to id)
        }
    }
    if (deleting && selected != null) {
        Confirm(stringResource(R.string.confirm_delete_folder), stringResource(R.string.bookmark_delete_keep_children),
            stringResource(R.string.delete), { deleting = false }) {
            val id = selected.s("id")
            store.launch {
                store.request("removeBookmarkFolder", "id" to id)
                store.reload()
                if (filter == id) filter = parent?.s("id")
            }
        }
    }
    moving?.let { key ->
        entries.find { it.s("id") == key }?.let { entry ->
            BookmarkDestinationPicker(destinations, entry.s("folder"), { moving = null }) { id ->
                store.change("moveBookmark", "id" to key, "folder" to id)
                moving = null
            }
        }
    }
}

@Composable
private fun ExploreHint(message: Int) {
    Text(stringResource(message), Modifier.padding(16.dp), color = MaterialTheme.colorScheme.onSurfaceVariant)
}

@Composable
private fun SiteRow(store: LibraryStore, row: RowData, saved: RowData?, canMove: Boolean,
                    move: () -> Unit, save: () -> Unit) {
    var menu by remember(row.s("url")) { mutableStateOf(false) }
    var rename by remember(row.s("url")) { mutableStateOf(false) }
    if (rename && saved != null) RenameDialog(store, saved, true) { rename = false }
    val host = Uri.parse(row.s("url")).host.orEmpty()
    val title = row.s("title").takeUnless { it.isBlank() || it == row.s("url") } ?: host
    Group {
        Row(Modifier.fillMaxWidth().clickable { store.tabs.open(row.s("url")) }
            .padding(start = 16.dp, end = 4.dp, top = 8.dp, bottom = 8.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            SiteTile(row.s("url"), title, 38.dp)
            Column(Modifier.weight(1f)) {
                Text(title, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (host != title) Text(host, style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            if (row.has("visited")) Text(timeOfDay(row.optLong("visited")), style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
            if (saved == null) IconButton(save) {
                Icon(Icons.Rounded.BookmarkBorder, stringResource(R.string.bookmark_page))
            } else Box {
                IconButton({ menu = true }) {
                    Icon(if (row.has("id")) Icons.Rounded.MoreHoriz else Icons.Rounded.Bookmark,
                        stringResource(R.string.manage_bookmark),
                        tint = if (row.has("id")) LocalContentColor.current else MaterialTheme.colorScheme.primary)
                }
                PopMenu(menu, { menu = false }) {
                    PopMenuItem({ Text(stringResource(R.string.rename)) }, { menu = false; rename = true })
                    if (saved.s("id") in store.tabs.hidden) PopMenuItem(
                        { Text(stringResource(R.string.show_shortcut)) },
                        { menu = false; store.tabs.hideShortcut(saved.s("id"), false) })
                    if (canMove) PopMenuItem({ Text(stringResource(R.string.move_to_folder)) },
                        { menu = false; move() })
                    PopMenuItem({ Text(stringResource(R.string.remove_bookmark)) }, {
                        menu = false
                        store.change("removeBookmark", "id" to saved.s("id"))
                    })
                }
            }
        }
    }
}
