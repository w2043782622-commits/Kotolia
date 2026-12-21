package com.siulyn.kotolia.library

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.outlined.Folder
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.CreateNewFolder
import androidx.compose.material.icons.outlined.Search
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.lazy.grid.*
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.shared.*

@Composable
private fun LibraryAction(icon: ImageVector, label: Int, onClick: () -> Unit) {
    IconButton(onClick = onClick) {
        Icon(icon, stringResource(label), modifier = Modifier.size(24.dp))
    }
}

@Composable
internal fun Library(store: LibraryStore, open: () -> Unit) {
    var searching by rememberSaveable { mutableStateOf(false) }
    var selected by rememberSaveable { mutableStateOf<String?>(null) }
    val list = rememberLazyGridState()
    val filters = rememberLazyListState()
    val media = remember(store.state) { store.media }
    val folders = remember(store.state) { store.state.list("folders") }
    val series = remember(store.state) { store.state.list("series") }
    var adding by remember { mutableStateOf(false) }
    var creating by rememberSaveable { mutableStateOf(false) }
    val folder = store.libraryFolder
    val current = folders.find { it.s("id") == folder }
    val all = remember(media, series) { LibraryContents(media, "all", "", series) }
    val contents = if (folder == "all") all else remember(media, folder, series) {
        LibraryContents(media, folder, "", series)
    }
    // Keep both scroll positions while the series screen replaces the library.
    val shelf = rememberLazyGridState()
    val pager = rememberPagerState { all.featured.size }
    val empty = media.isEmpty() && series.isEmpty() && folders.isEmpty()
    var editId by rememberSaveable { mutableStateOf<String?>(null) }
    var moveId by rememberSaveable { mutableStateOf<String?>(null) }
    var deleteFolder by rememberSaveable { mutableStateOf(false) }
    var removeId by rememberSaveable { mutableStateOf<String?>(null) }
    val choices = listOf(
        CollectionChoice("all", stringResource(R.string.all_videos), Icons.Rounded.VideoLibrary),
        CollectionChoice("favorites", stringResource(R.string.favorites), Icons.Rounded.Star),
        CollectionChoice("", stringResource(R.string.unfiled), Icons.Rounded.Inbox),
    ) + folders.map { CollectionChoice(it.s("id"), it.s("title"), Icons.Rounded.Folder) }
    val options: (@Composable () -> Unit)? = if (current == null) null else {
        { FolderActions({ editId = folder }, { deleteFolder = true }) }
    }
    fun choose(id: String) {
        if (id != store.libraryFolder && shelf.firstVisibleItemIndex > 0) shelf.requestScrollToItem(0)
        store.libraryFolder = id
        list.requestScrollToItem(0)
        if (id == "all") filters.requestScrollToItem(0)
    }

    var browsing by rememberSaveable { mutableStateOf(false) }
    val showHome = !browsing && media.isNotEmpty()
    val canGoHome = !showHome && media.isNotEmpty()
    fun goHome() {
        choose("all")
        browsing = false
    }
    BackHandler(canGoHome || folder != "all") { goHome() }
    val active = series.find { it.s("id") == selected }
    BackHandler(selected != null) { selected = null }
    if (searching) LibrarySearch(store, media) { searching = false }
    if (creating) SeriesNameDialog(store, { creating = false }, folder = current?.s("id").orEmpty()) { id ->
        if (folder == "favorites") choose("all")
        selected = id
    }
    LaunchedEffect(selected, active == null) { if (active == null) selected = null }
    if (active != null) {
        Box(Modifier.fillMaxSize().padding(bottom = LocalDockInset.current)) {
            SeriesDetail(store, active, { selected = null }, { removeId = it })
        }
    } else PageSlide(showHome, forward = { _, home -> !home }) { home ->
        Column(Modifier.fillMaxSize().padding(bottom = if (home) 0.dp else LocalDockInset.current)) {
            val actions: @Composable () -> Unit = {
                if (media.isNotEmpty()) LibraryAction(Icons.Outlined.Search, R.string.search_videos) { searching = true }
                if (home) LibraryAction(Icons.Outlined.Folder, R.string.manage_library) { browsing = true }
                Box {
                    LibraryAction(Icons.Outlined.Add, R.string.series_add_menu) { adding = true }
                    DropdownMenu(adding, { adding = false }) {
                        DropdownMenuItem({ Text(stringResource(R.string.import_video)) }, { adding = false; open() },
                            leadingIcon = { Icon(Icons.Rounded.VideoFile, null) })
                        DropdownMenuItem({ Text(stringResource(R.string.series_new)) }, { adding = false; creating = true },
                            leadingIcon = { Icon(Icons.Rounded.VideoLibrary, null) })
                        DropdownMenuItem({ Text(stringResource(R.string.new_folder)) }, { adding = false; editId = "" },
                            leadingIcon = { Icon(Icons.Outlined.CreateNewFolder, null) })
                    }
                }
            }
            if (!home) Row(Modifier.padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                if (media.isNotEmpty()) LibraryAction(Icons.AutoMirrored.Rounded.ArrowBack, R.string.back, ::goHome)
                PageHeader(stringResource(R.string.library), actions)
            }
            if (empty) {
                Home(open) { store.tab = 0 }
            } else BoxWithConstraints(Modifier.fillMaxSize()) {
                val split = maxWidth >= 760.dp
                val available = maxWidth - (if (split) 254.dp else 0.dp) - 32.dp
                val shelfWidth = minOf(352.dp, if (contents.inProgress.size == 1) available else available * .80f)
                val fullRow: LazyGridItemSpanScope.() -> GridItemSpan = { GridItemSpan(maxLineSpan) }
                val card: @Composable (RowData, Boolean) -> Unit = { item, resume ->
                    val group = contents.episodes[item.collectionId].orEmpty()
                    val cover = contents.coverFor(item)
                    LibraryCard(store, item, cover, resume, group.size, { selected = item.collectionId },
                        { moveId = item.s("id") }, { removeId = item.s("id") })
                }
                val filterBar: @Composable () -> Unit = {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        LazyRow(Modifier.weight(1f), state = filters, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            items(choices, key = { it.id }) { choice ->
                                FilterChip(folder == choice.id, { choose(choice.id) },
                                    label = { Text(choice.title, maxLines = 1) },
                                    leadingIcon = { Icon(choice.icon, null, Modifier.size(17.dp)) })
                            }
                        }
                        options?.invoke()
                    }
                }
                Row {
                    if (split) CollectionFilters(choices, folder, ::choose, contents.counts, side = true, folderActions = options)
                    if (home) {
                        LibrarySpotlight(store, all, contents, shelf, pager, choices, ::choose, actions,
                            episodes = { selected = it }, move = { moveId = it }, remove = { removeId = it })
                        return@Row
                    }
                    if (contents.isEmpty) {
                        Column(Modifier.weight(1f).fillMaxHeight()) {
                            if (!split) Box(Modifier.padding(horizontal = 16.dp)) { filterBar() }
                            if (folder == "all") Home(open) { store.tab = 0 }
                            else EmptyLibraryFilter(folder) { choose("all") }
                        }
                        return@Row
                    }
                    LazyVerticalGrid(
                        columns = GridCells.Adaptive(148.dp), modifier = Modifier.weight(1f).fillMaxHeight(), state = list,
                        contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 18.dp),
                        verticalArrangement = Arrangement.spacedBy(12.dp),
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        if (!split) item("folders", span = fullRow) { filterBar() }
                        val hasResume = contents.inProgress.isNotEmpty()
                        if (hasResume) {
                            item("continue", span = fullRow) { LibraryHeading(R.string.continue_watching) }
                            item("shelf", span = fullRow) {
                                LazyRow(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                                    items(contents.inProgress, key = { it.collectionId }) { video ->
                                        Box(Modifier.width(shelfWidth)) { card(video, true) }
                                    }
                                }
                            }
                        }
                        if (contents.showGrid) {
                            if (hasResume) item("allVideos", span = fullRow) { LibraryHeading(R.string.all_videos) }
                            items(contents.emptySeries, key = { it.s("id") }) { item ->
                                EmptySeriesCard(store, item) { selected = item.s("id") }
                            }
                            items(contents.videos, key = { it.collectionId }) { card(it, false) }
                        }
                    }
                }
            }
        }
    }
    editId?.let { key ->
        val folderItem = if (key.isEmpty()) RowData() else folders.find { it.s("id") == key }
        if (folderItem != null) EditFolder(folderItem, stringResource(R.string.new_folder), { editId = null }) {
            store.change("folder", "id" to key, "title" to it)
        }
    }
    if (deleteFolder && current != null) {
        Confirm(stringResource(R.string.confirm_delete_folder), stringResource(R.string.keep_folder_videos),
            stringResource(R.string.delete), { deleteFolder = false }) {
            store.change("removeFolder", "id" to current.s("id"))
            choose("all")
        }
    }
    moveId?.let { key ->
        media.find { it.s("id") == key }?.let { video ->
            FolderPicker(folders, video.s("folder"), { moveId = null }) { id ->
                store.change("moveMedia", "id" to key, "folder" to id)
                moveId = null
            }
        }
    }
    removeId?.let { key ->
        media.find { it.s("id") == key }?.let { item ->
            val message = when {
                item.s("kind") == "online_stream" -> R.string.remove_stream_detail
                item.s("reference").isNotEmpty() -> R.string.remove_link_detail
                else -> R.string.remove_copy_detail
            }
            Confirm(
                stringResource(R.string.confirm_remove_video),
                item.s("title") + "\n\n" + stringResource(message),
                stringResource(R.string.remove), { removeId = null },
            ) { store.removeMedia(item) }
        }
    }
}

@Composable
private fun LibraryHeading(@androidx.annotation.StringRes title: Int) {
    Text(stringResource(title), Modifier.padding(top = 6.dp).semantics { heading() },
        style = MaterialTheme.typography.titleMedium)
}
