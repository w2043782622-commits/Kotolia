package com.siulyn.kotolia.library

import com.siulyn.kotolia.core.Settings
import com.siulyn.kotolia.core.get
import com.siulyn.kotolia.core.set
import androidx.core.content.edit
import androidx.compose.animation.*
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.*
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.*
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.pager.PagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.shared.*
import kotlin.math.abs

/** What a scope chip or a card can ask the library to do. */
internal class LibraryActions(
    val choose: (String) -> Unit, val connect: () -> Unit, val episodes: (String) -> Unit,
    val move: (String) -> Unit, val remove: (String) -> Unit, val inspect: (MediaServer, RowData) -> Unit,
    val remote: (server: String, title: RowData, play: Boolean) -> Unit,
    val index: (RemoteShelf) -> Unit,
)

/** Two film columns and three posters share one grid. Six tracks divide evenly for both. */
internal class ShelfColumns(width: Dp, large: Boolean) {
    val films = (width / (if (large) 272.dp else 170.dp)).toInt().coerceIn(1, 5)
    val posters = if (large) films + 1 else (films * 3 + 1) / 2
    val tracks = films * posters
}

@Composable
internal fun LibraryHome(
    store: LibraryStore, contents: LibraryContents, grid: LibraryContents, onStage: LibraryContents, root: FolderLevel?,
    shelf: LazyGridState, chips: LazyListState, chosen: String, dissolve: Dissolve, pager: PagerState, choices: List<CollectionChoice>, actions: LibraryActions,
    folderMenu: (@Composable () -> Unit)?, tools: @Composable () -> Unit, welcome: @Composable () -> Unit,
) {
    var sort by remember {
        val saved = store.prefs[Settings.librarySort]
        mutableStateOf(LibrarySort.entries.firstOrNull { it.name == saved } ?: LibrarySort.Added)
    }
    val ordered = remember(grid, sort) { grid.orderedVideos(sort) }
    val colors = MaterialTheme.colorScheme
    val featured = onStage.featured
    val ambients = featured.map { rememberAmbient(store, onStage.coverFor(it)) }
    // Read only while drawing, so dragging between films never recomposes the shelf.
    val tone = {
        if (ambients.isEmpty()) Ambient.Default else {
            val at = pager.currentPage.coerceIn(ambients.indices)
            val shift = pager.currentPageOffsetFraction
            mix(ambients[at], ambients[(at + if (shift > 0) 1 else -1).coerceIn(ambients.indices)], abs(shift))
        }
    }
    val tint = if (colors.background.luminance() < .5f) .10f else .09f
    val page = { lerp(colors.background, tone().glow, tint) }
    val density = LocalDensity.current
    val status = with(density) { WindowInsets.statusBars.getTop(this).toDp() }
    val edges = pageEdges()
    BoxWithConstraints(Modifier.fillMaxSize().then(dissolve.modifier()).drawBehind { drawRect(page()) }) {
        // On its side a phone shows the picture and the whole row of sources, clear of the dock.
        val low = maxHeight < 480.dp && density.fontScale < 1.2f
        val stage = if (featured.isEmpty()) 0.dp else if (low) (maxHeight - LocalDockInset.current - 40.dp).coerceIn(240.dp, 320.dp) else
            (maxHeight * .64f).coerceIn(300.dp, maxOf(300.dp, minOf(maxWidth * 1.36f, 720.dp)))
        val barHeight = status + 112.dp
        val pinAt = with(density) { (stage - barHeight + 58.dp).roundToPx() }
        val barTop = with(density) { (status + 54.dp).roundToPx() }
        val pinned by remember(barTop) {
            derivedStateOf {
                val row = shelf.layoutInfo.visibleItemsInfo.find { it.key == "scopes" }
                if (row == null) shelf.firstVisibleItemIndex > 1 else row.offset.y < barTop
            }
        }
        val room = maxWidth - edges.width
        val columns = remember(room, density.fontScale > 1.5f) { ShelfColumns(room, density.fontScale > 1.5f) }
        // A shelf chosen while the chips are pinned starts from its first row.
        var shown by rememberSaveable { mutableStateOf(store.libraryFolder) }
        LaunchedEffect(store.libraryFolder) {
            if (shown == store.libraryFolder) return@LaunchedEffect
            shown = store.libraryFolder
            if (stage > 0.dp && pinned) shelf.scrollToItem(0, pinAt + 2) else if (stage == 0.dp) shelf.scrollToItem(0)
        }
        // A chosen source may sit past the edge, or have only just been connected.
        val before = with(density) { 72.dp.roundToPx() }
        LaunchedEffect(chosen, choices.size) {
            val at = choices.indexOfFirst { it.id == chosen }
            val item = chips.layoutInfo.visibleItemsInfo.find { it.key == chosen }
            val end = chips.layoutInfo.viewportEndOffset
            if (at >= 0 && (item == null || item.offset < 0 || item.offset + item.size > end)) chips.animateScrollToItem(at, if (at == 0) 0 else -before)
        }
        val scopes: @Composable () -> Unit = { ScopeChips(choices, chosen, chips, actions.choose, actions.connect) }
        // Short shelves, and folders still loading, leave enough room to keep the chips at the top.
        val open = maxHeight - barHeight - LocalDockInset.current
        fun below(rows: Int) = (open - 170.dp * rows).coerceAtLeast(0.dp)
        val whole: LazyGridItemSpanScope.() -> GridItemSpan = { GridItemSpan(maxLineSpan) }
        LazyVerticalGrid(GridCells.Fixed(columns.tracks), Modifier.fillMaxSize(), state = shelf,
            contentPadding = PaddingValues(start = edges.start, end = edges.end, bottom = LocalDockInset.current + 16.dp)) {
            item("stage", span = whole) {
                if (featured.isNotEmpty()) Stage(store, onStage, pager, stage, tone, page,
                    { if (shelf.firstVisibleItemIndex == 0) shelf.firstVisibleItemScrollOffset else 0 },
                    bar = { StageBar(status, tools) }, actions.episodes, actions.move, actions.remove, actions.remote)
                else Column(Modifier.padding(top = status)) {
                    Row(Modifier.fillMaxWidth().padding(start = 20.dp, end = 8.dp, top = 6.dp),
                        verticalAlignment = Alignment.CenterVertically) {
                        Text(stringResource(R.string.library), Modifier.weight(1f).semantics { heading() },
                            style = MaterialTheme.typography.headlineLarge)
                        tools()
                    }
                    welcome()
                }
            }
            // With nothing to choose between yet, the welcome already offers every way to begin.
            val choosable = !contents.isEmpty || store.libraryFolder != "all" ||
                choices.any { it.id !in setOf("all", deviceScope, "favorites", "") }
            if (choosable) item("scopes", span = whole) { Box(Modifier.height(58.dp)) { if (!pinned) scopes() } }
            val remote = store.remote.shelves.find { it.server.scope == store.libraryFolder }
            if (root != null && remote != null && remote.libraries.isNotEmpty()) {
                remoteLibraries(store, remote, { store.remote.refresh(remote.server.id) }, { actions.index(remote) }) { actions.inspect(remote.server, it) }
                val fits = ((room - 30.dp) / 126.dp).toInt()
                remote.wall?.takeIf { it.worthwhile(fits) }?.let { wall ->
                    remoteWall(store, remote.server, wall, columns.posters, columns.films) { actions.inspect(remote.server, it) }
                }
                return@LazyVerticalGrid
            }
            if (root != null) {
                shareHeading(root)
                folderTitles(store, root, columns.posters, columns.films) { actions.inspect(root.server, it) }
                item("room", span = whole) { Spacer(Modifier.height(below((root.visible.size + columns.posters - 1) / columns.posters))) }
                return@LazyVerticalGrid
            }
            if (store.libraryFolder == "all") store.remote.shelves.forEach { remote ->
                item("server-" + remote.server.id, span = whole) {
                    RemoteRail(store, remote, { actions.choose(remote.server.scope) }) { actions.inspect(remote.server, it) }
                }
            }
            if (!contents.isEmpty) item("controls", span = whole) {
                ShelfHeading(choices, store.libraryFolder, folderMenu, sort) {
                    sort = it
                    store.prefs.edit { this[Settings.librarySort] = it.name }
                }
            }
            if (grid.isEmpty && !contents.isEmpty) item("empty", span = whole) { EmptyScope(store.libraryFolder) { actions.choose("all") } }
            val span: LazyGridItemSpanScope.(Int) -> GridItemSpan = { GridItemSpan(columns.posters) }
            items(ordered.size, key = { store.libraryFolder + ordered[it].collectionId }, span = span) { index ->
                Box(Modifier.animateItem(fadeInSpec = null, fadeOutSpec = null).shelfInsets(index, columns.films)) {
                    ShelfCard(store, grid, ordered[index], actions)
                }
            }
            items(grid.emptySeries.size, key = { store.libraryFolder + grid.emptySeries[it].s("id") }, span = span) { index ->
                val item = grid.emptySeries[index]
                Box(Modifier.animateItem(fadeInSpec = null, fadeOutSpec = null).shelfInsets(index + ordered.size, columns.films)) {
                    EmptySeriesCard(store, item) { actions.episodes(item.s("id")) }
                }
            }
            if (ordered.isNotEmpty()) item("hint", span = whole) {
                Text(stringResource(R.string.library_hold_hint), Modifier.padding(horizontal = 32.dp, vertical = 12.dp),
                    style = MaterialTheme.typography.bodySmall, color = colors.onSurfaceVariant, textAlign = TextAlign.Center)
            }
            if (store.libraryFolder != "all") item("room", span = whole) { Spacer(Modifier.height(below((ordered.size + columns.films - 1) / columns.films))) }
        }
        StatusBarOnPicture(stage > 0.dp && !pinned)
        AnimatedVisibility(pinned, enter = fadeIn(), exit = fadeOut()) {
            Column(Modifier.fillMaxWidth().drawBehind { drawRect(page()) }.padding(top = status).within(edges)) {
                Row(Modifier.fillMaxWidth().height(54.dp).padding(start = 20.dp, end = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(stringResource(R.string.library), Modifier.weight(1f), style = MaterialTheme.typography.titleLarge)
                    tools()
                }
                Box(Modifier.height(58.dp)) { scopes() }
            }
        }
    }
}

@Composable
private fun StageBar(top: Dp, tools: @Composable () -> Unit) {
    Row(Modifier.fillMaxWidth().padding(top = top + 4.dp, start = 16.dp, end = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        KotoliaLogo(Modifier.height(38.dp))
        Text("Kotolia", Modifier.padding(start = 6.dp).weight(1f), color = Color.White,
            style = MaterialTheme.typography.titleLarge, maxLines = 1)
        CompositionLocalProvider(LocalContentColor provides Color.White) { tools() }
    }
}

internal fun Modifier.shelfInsets(index: Int, columns: Int, gap: Dp = 12.dp, bottom: Dp = 16.dp): Modifier {
    val (start, end) = tileInsets(index % columns, columns, gap)
    return padding(start = start, end = end, bottom = bottom)
}

/** Equal tile widths with 20 dp outer margins, inside a grid that is otherwise edge to edge. */
internal fun tileInsets(column: Int, columns: Int, gap: Dp): Pair<Dp, Dp> {
    val margin = 20.dp
    // Many columns need a little more air between them, or the inner tiles would have to give some back.
    val between = if (columns < 2) gap else maxOf(gap, margin * (columns - 2) / (columns - 1))
    val step = (margin * 2 - between) / columns
    fun inset(steps: Int) = (margin - step * steps).coerceAtLeast(0.dp)
    return inset(column) to inset(columns - 1 - column)
}

/** Everything that can fill the shelf: collections, folders and servers, in one row. */
@Composable
private fun ScopeChips(
    choices: List<CollectionChoice>, current: String, state: LazyListState, choose: (String) -> Unit, connect: () -> Unit,
) {
    LazyRow(Modifier.fillMaxWidth(), state = state, contentPadding = PaddingValues(horizontal = 20.dp, vertical = 5.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        // Until a server is connected, the row offers one before the user's own collections.
        val sources = choices.takeWhile { it.id != "favorites" }
        items(sources, key = { it.id }) { ScopeChip(it, current, choose) }
        if (sources.size == 1) item("connect") { ScopeChip(stringResource(R.string.library_connect), Icons.Rounded.Add, false, connect) }
        items(choices.drop(sources.size), key = { it.id }) { ScopeChip(it, current, choose) }
    }
}

@Composable
private fun ScopeChip(choice: CollectionChoice, current: String, choose: (String) -> Unit) =
    ScopeChip(choice.title, if (choice.id == "all") null else choice.icon, choice.id == current) { choose(choice.id) }

@Composable
private fun ScopeChip(title: String, icon: androidx.compose.ui.graphics.vector.ImageVector?, active: Boolean, click: () -> Unit) {
    val colors = MaterialTheme.colorScheme
    val dark = colors.background.luminance() < .5f
    val fill by animateColorAsState(if (active) colors.onBackground else if (dark) colors.onBackground.copy(.09f) else colors.surface.copy(.82f), label = "Scope")
    val ink by animateColorAsState(if (active) colors.background else colors.onBackground, label = "Scope ink")
    val press = remember { MutableInteractionSource() }
    Row(Modifier.minimumInteractiveComponentSize().pressScale(press, .94f).heightIn(min = 40.dp).background(fill, CircleShape)
        .clickable(press, null, role = androidx.compose.ui.semantics.Role.Tab, onClick = click)
        .semantics { selected = active }.padding(horizontal = 15.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        if (icon != null) Icon(icon, null, Modifier.size(17.dp), tint = ink)
        Text(title, color = ink, style = MaterialTheme.typography.labelLarge, maxLines = 1)
    }
}

@Composable
private fun ShelfHeading(
    choices: List<CollectionChoice>, folder: String, menu: (@Composable () -> Unit)?,
    sort: LibrarySort, onSort: (LibrarySort) -> Unit,
) {
    var sorting by remember { mutableStateOf(false) }
    val title = choices.firstOrNull { it.id == folder && folder != "all" }?.title ?: stringResource(R.string.video_library)
    val colors = MaterialTheme.colorScheme
    Row(Modifier.fillMaxWidth().padding(start = 20.dp, end = 12.dp, top = 8.dp, bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(title, Modifier.weight(1f).semantics { heading() }, style = MaterialTheme.typography.titleLarge,
            maxLines = 1, overflow = TextOverflow.Ellipsis)
        menu?.invoke()
        Box {
            val label = stringResource(sort.label)
            TextButton({ sorting = true }, contentPadding = PaddingValues(horizontal = 8.dp)) {
                val large = LocalDensity.current.fontScale > 1.5f
                if (!large) Text(label)
                Icon(Icons.Rounded.SwapVert, if (large) label else null, Modifier.padding(start = 4.dp).size(18.dp))
            }
            PopMenu(sorting, { sorting = false }) {
                LibrarySort.entries.forEach { option ->
                    PopMenuItem(
                        text = { Text(stringResource(option.label)) },
                        trailingIcon = { if (option == sort) Icon(Icons.Rounded.Check, null, tint = colors.primary) },
                        onClick = { sorting = false; onSort(option) },
                    )
                }
            }
        }
    }
}

private val LibrarySort.label: Int
    get() = when (this) {
        LibrarySort.Added -> R.string.library_recently_added
        LibrarySort.Played -> R.string.library_recently_played
        LibrarySort.Title -> R.string.library_by_title
    }

@Composable
private fun EmptyScope(folder: String, showAll: () -> Unit) {
    val (title, hint) = when (folder) {
        "favorites" -> R.string.no_favorites_yet to R.string.library_star_hint
        "" -> R.string.no_unfiled_videos to null
        deviceScope -> R.string.no_videos_yet to null
        else -> R.string.folder_is_empty to R.string.move_to_folder_hint
    }
    Column(Modifier.fillMaxWidth().padding(horizontal = 32.dp, vertical = 28.dp), horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(stringResource(title), style = MaterialTheme.typography.titleMedium)
        if (hint != null) Text(stringResource(hint), color = MaterialTheme.colorScheme.onSurfaceVariant,
            style = MaterialTheme.typography.bodyMedium, textAlign = TextAlign.Center)
        TextButton(showAll) { Text(stringResource(R.string.view_all_videos)) }
    }
}

/** Where a film lives. Local files and servers share the shelf, so each one says where it comes from. */
@Composable
internal fun SourceLabel(store: LibraryStore, video: RowData, color: Color) {
    val server = store.remote.named(video.serverId)
    val (icon, name) = when {
        video.s("kind") == "downloaded" -> Icons.Rounded.DownloadDone to stringResource(R.string.downloaded)
        video.serverId != null -> (server?.type?.icon ?: Icons.Rounded.Dns) to (server?.name ?: stringResource(R.string.source_server))
        video.s("kind") == "online_stream" -> Icons.Rounded.Language to stringResource(R.string.online_video)
        else -> Icons.Rounded.PhoneAndroid to stringResource(R.string.source_device)
    }
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        Icon(icon, null, Modifier.size(14.dp), tint = color)
        Text(name, color = color, style = MaterialTheme.typography.bodySmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
private fun ShelfCard(store: LibraryStore, grid: LibraryContents, video: RowData, actions: LibraryActions) {
    val id = video.s("id")
    val menu = remember(id) { mutableStateOf(false) }
    val origin = remember(id) { CoverOrigin() }
    val press = remember { MutableInteractionSource() }
    val haptic = androidx.compose.ui.platform.LocalHapticFeedback.current
    val duration = video.optLong("duration")
    val watched = if (duration > 0) (video.optLong("position").toFloat() / duration).coerceIn(0f, 1f) else 0f
    val open = { if (video.isEpisode) actions.episodes(video.collectionId) else store.openMedia(video, origin) }
    val hold: (() -> Unit)? = if (video.isEpisode) null else ({
        haptic.performHapticFeedback(androidx.compose.ui.hapticfeedback.HapticFeedbackType.LongPress)
        menu.value = true
    })
    Column(Modifier.fillMaxWidth().pressScale(press).combinedClickable(press, null,
        onClickLabel = stringResource(if (video.isEpisode) R.string.library_episodes else R.string.play), onClick = open,
        onLongClickLabel = hold?.let { stringResource(R.string.video_actions, video.displayTitle) }, onLongClick = hold)) {
        val lift by animateFloatAsState(if (menu.value) 1.05f else 1f, spring(.6f, 420f), label = "Lift")
        Box(Modifier.fillMaxWidth().aspectRatio(1.6f).graphicsLayer { scaleX = lift; scaleY = lift }) {
            VideoCover(store, grid.coverFor(video), Modifier.matchParentSize(), origin = origin)
            if (video.isEpisode) SeriesArtwork(store, video.collectionId, Modifier.matchParentSize())
            val badge = if (video.isEpisode) grid.episodes[video.collectionId].orEmpty().size.let { androidx.compose.ui.res.pluralStringResource(R.plurals.series_count, it, it) }
                else if (duration > 0) clock(duration) else null
            if (badge != null) Text(badge, Modifier.align(Alignment.TopEnd).padding(8.dp)
                .background(Color.Black.copy(.55f), CircleShape).padding(horizontal = 8.dp, vertical = 3.dp),
                color = Color.White, style = MaterialTheme.typography.labelSmall)
            if (watched > 0f) WatchedBar(watched, Modifier.align(Alignment.BottomCenter).padding(8.dp))
            Box(Modifier.matchParentSize()) {
                if (!video.isEpisode) VideoMenu(store, video, { actions.move(id) }, { actions.remove(id) }, menu, button = false)
            }
        }
        Text(video.displayTitle, Modifier.padding(top = 9.dp, start = 2.dp), style = MaterialTheme.typography.titleSmall,
            maxLines = 1, overflow = TextOverflow.Ellipsis)
        Box(Modifier.padding(top = 3.dp, start = 2.dp)) { SourceLabel(store, video, MaterialTheme.colorScheme.onSurfaceVariant) }
    }
}

/** Coral always means the same thing: how far into the film you are. */
@Composable
internal fun WatchedBar(amount: Float, modifier: Modifier = Modifier) {
    Box(modifier.fillMaxWidth().height(4.dp).background(Color.White.copy(.42f), CircleShape)) {
        Box(Modifier.fillMaxWidth(amount).fillMaxHeight().background(Color(0xFFFF7F68), CircleShape))
    }
}
