package com.siulyn.kotolia.browser

import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.ArrowForward
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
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
                horizontalAlignment = Alignment.CenterHorizontally) { HomeLinks(store, open) }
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
                contentPadding = PaddingValues(bottom = 18.dp)) {
                if (browsingHistory) {
                    if (history.isEmpty()) item { ExploreHint(R.string.history_empty) }
                    items(history) { row ->
                        val saved = byUrl[row.s("url")]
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
private fun ExploreHome(store: LibraryStore, draft: MutableState<String>, inline: Boolean, open: (ExplorePage) -> Unit) {
    // A draft survives posture changes in memory only.
    var input by draft
    var invalid by remember { mutableStateOf(false) }
    val text = input.trim()
    var engine by remember { mutableStateOf(store.defaultEngine()) }
    fun go() {
        val url = store.destination(text, engine)
        if (url == null) invalid = true
        else if (videoPattern.containsMatchIn(url))
            store.watch(url, Uri.parse(url).lastPathSegment ?: store.message(R.string.web_video))
        else store.tabs.open(url)
    }
    BoxWithConstraints(Modifier.fillMaxSize().imePadding(), contentAlignment = Alignment.Center) {
        val logoHeight = minOf(144.dp, maxHeight * 0.20f, maxHeight - 326.dp)
        // Keep the search field reachable as the shortcuts grow.
        val lift = if (inline && maxHeight > 510.dp) (logoHeight - 66.dp).coerceAtLeast(0.dp) else 0.dp
        Column(Modifier.widthIn(max = 600.dp).fillMaxWidth().verticalScroll(rememberScrollState())
            .padding(start = 20.dp, end = 20.dp, top = 12.dp, bottom = 12.dp + lift),
            horizontalAlignment = Alignment.CenterHorizontally) {
            if (logoHeight >= 60.dp) {
                KotoliaLogo(Modifier.height(logoHeight))
                Text("Kotolia", Modifier.padding(top = 8.dp, bottom = 24.dp).semantics { heading() },
                    style = MaterialTheme.typography.headlineLarge, fontWeight = FontWeight.Black,
                    color = MaterialTheme.colorScheme.onPrimaryContainer)
            }
            OutlinedTextField(
                input, { input = it; invalid = false },
                placeholder = { Text(stringResource(R.string.explore_search), maxLines = 1, overflow = TextOverflow.Ellipsis) },
                singleLine = true, isError = invalid, modifier = Modifier.fillMaxWidth(), shape = RoundedCornerShape(32.dp),
                colors = OutlinedTextFieldDefaults.colors(
                    unfocusedContainerColor = MaterialTheme.colorScheme.surface,
                    focusedContainerColor = MaterialTheme.colorScheme.surface,
                    unfocusedBorderColor = MaterialTheme.colorScheme.outlineVariant),
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Text, imeAction = ImeAction.Go,
                    autoCorrectEnabled = false),
                keyboardActions = KeyboardActions(onGo = { go() }),
                leadingIcon = { EngineMenu(engine) { engine = it } },
                trailingIcon = {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        if (input.isNotBlank()) IconButton({ input = ""; invalid = false }) {
                            Icon(Icons.Rounded.Close, stringResource(R.string.clear))
                        }
                        FilledIconButton(::go, enabled = input.isNotBlank()) {
                            Icon(Icons.AutoMirrored.Rounded.ArrowForward, stringResource(R.string.go))
                        }
                    }
                },
            )
            if (invalid) Text(stringResource(R.string.browser_address_error),
                color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall)
            if (inline) HomeLinks(store, open)
        }
    }
}

@Composable
private fun HomeLinks(store: LibraryStore, open: (ExplorePage) -> Unit) {
    Shortcuts(open)
    var removing by remember { mutableStateOf<String?>(null) }
    removing?.let { id ->
        Confirm(stringResource(R.string.hide_shortcut), stringResource(R.string.keep_bookmark),
            stringResource(R.string.remove), { removing = null }) {
            store.tabs.hideShortcut(id, true)
            removing = null
        }
    }
    val bookmarks = remember(store.state, store.tabs.hidden) {
        store.state.list("bookmarks").filterNot { it.s("id") in store.tabs.hidden }.take(8)
    }
    if (bookmarks.isNotEmpty()) BoxWithConstraints(Modifier.widthIn(max = 440.dp).fillMaxWidth().padding(top = 16.dp)) {
        val count = if (maxWidth < 264.dp) 3 else 4
        Column {
            bookmarks.chunked(count).forEach { batch ->
                Row {
                    batch.forEach { row ->
                        val link = row.s("url")
                        Column(Modifier.weight(1f).combinedClickable(
                            onClick = { store.tabs.open(link) },
                            onLongClickLabel = stringResource(R.string.hide_shortcut),
                            onLongClick = { removing = row.s("id") }).padding(6.dp),
                            horizontalAlignment = Alignment.CenterHorizontally) {
                            Surface(shape = RoundedCornerShape(14.dp), color = MaterialTheme.colorScheme.surface) {
                                Box(Modifier.size(44.dp), contentAlignment = Alignment.Center) {
                                    SiteIcon(link) { Icon(Icons.Rounded.Language, null) }
                                }
                            }
                            Text(row.s("title").ifBlank { Uri.parse(link).host.orEmpty() },
                                Modifier.padding(top = 6.dp), maxLines = 1, overflow = TextOverflow.Ellipsis,
                                style = MaterialTheme.typography.labelMedium)
                        }
                    }
                    repeat(count - batch.size) { Spacer(Modifier.weight(1f)) }
                }
            }
        }
    }
    if (store.tabs.showOnHome) TabShortcuts(store.tabs)
}

@Composable
private fun Shortcuts(open: (ExplorePage) -> Unit) {
    Row(Modifier.widthIn(max = 390.dp).padding(top = 18.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Shortcut(Icons.Rounded.Bookmark, R.string.bookmarks) { open(ExplorePage.Bookmarks) }
        Shortcut(Icons.Rounded.PlayArrow, R.string.play_history) { open(ExplorePage.Playback) }
        Shortcut(Icons.Rounded.History, R.string.recent_pages) { open(ExplorePage.History) }
    }
}

@Composable
private fun RowScope.Shortcut(icon: ImageVector, title: Int, action: () -> Unit) {
    Surface(onClick = action, modifier = Modifier.weight(1f), shape = MaterialTheme.shapes.medium,
        color = MaterialTheme.colorScheme.surface) {
        Column(Modifier.padding(horizontal = 4.dp, vertical = 15.dp),
            horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(icon, null, Modifier.size(25.dp), tint = MaterialTheme.colorScheme.primary)
            Text(stringResource(title), style = MaterialTheme.typography.labelLarge,
                textAlign = TextAlign.Center)
        }
    }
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
            SiteIcon(row.s("url")) {
                Icon(if (row.has("id")) Icons.Rounded.Bookmark else Icons.Rounded.History,
                    null, tint = MaterialTheme.colorScheme.primary)
            }
            Column(Modifier.weight(1f)) {
                Text(title, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (host != title) Text(host, style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            if (saved == null) IconButton(save) {
                Icon(Icons.Rounded.BookmarkBorder, stringResource(R.string.bookmark_page))
            } else Box {
                IconButton({ menu = true }) {
                    Icon(if (row.has("id")) Icons.Rounded.MoreHoriz else Icons.Rounded.Bookmark,
                        stringResource(R.string.manage_bookmark))
                }
                DropdownMenu(menu, { menu = false }) {
                    DropdownMenuItem({ Text(stringResource(R.string.rename)) }, { menu = false; rename = true })
                    if (saved.s("id") in store.tabs.hidden) DropdownMenuItem(
                        { Text(stringResource(R.string.show_shortcut)) },
                        { menu = false; store.tabs.hideShortcut(saved.s("id"), false) })
                    if (canMove) DropdownMenuItem({ Text(stringResource(R.string.move_to_folder)) },
                        { menu = false; move() })
                    DropdownMenuItem({ Text(stringResource(R.string.remove_bookmark)) }, {
                        menu = false
                        store.change("removeBookmark", "id" to saved.s("id"))
                    })
                }
            }
        }
    }
}
