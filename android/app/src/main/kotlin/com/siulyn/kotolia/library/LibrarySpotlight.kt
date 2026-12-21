package com.siulyn.kotolia.library

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.grid.*
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.PagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.PlaylistPlay
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.ClosedCaption
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.SwapVert
import androidx.compose.material.icons.rounded.VideoLibrary
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.shared.CollectionChoice
import com.siulyn.kotolia.shared.KotoliaLogo
import com.siulyn.kotolia.shared.LocalDockInset

@Composable
internal fun LibrarySpotlight(
    store: LibraryStore, contents: LibraryContents, grid: LibraryContents,
    shelf: LazyGridState, pager: PagerState, choices: List<CollectionChoice>,
    choose: (String) -> Unit, actions: @Composable () -> Unit, episodes: (String) -> Unit,
    move: (String) -> Unit, remove: (String) -> Unit,
) {
    var sort by remember {
        val saved = store.prefs.getString("librarySort", null)
        mutableStateOf(LibrarySort.entries.firstOrNull { it.name == saved } ?: LibrarySort.Added)
    }
    val ordered = remember(grid, sort) { grid.orderedVideos(sort) }
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val height = minOf(maxWidth * .84f, maxOf(190.dp, (maxHeight - LocalDockInset.current) * .42f))
        val minimum = if (LocalDensity.current.fontScale > 1.5f) 272.dp else 150.dp
        val columns = ((maxWidth - 20.dp) / minimum).toInt().coerceIn(1, 5)
        val fullRow: LazyGridItemSpanScope.() -> GridItemSpan = { GridItemSpan(maxLineSpan) }
        LazyVerticalGrid(
            columns = GridCells.Fixed(columns), modifier = Modifier.fillMaxSize(), state = shelf,
            contentPadding = PaddingValues(bottom = LocalDockInset.current + 12.dp),
        ) {
            item("spotlight", span = fullRow) {
                FeaturedVideo(store, contents, pager, height, actions, episodes, move, remove)
            }
            item("controls", span = fullRow) {
                LibraryControls(choices, store.libraryFolder, choose, sort, Modifier.padding(horizontal = 16.dp)) {
                    sort = it
                    store.prefs.edit().putString("librarySort", it.name).apply()
                }
            }
            if (grid.isEmpty) item("empty", span = fullRow) {
                val message = when (store.libraryFolder) {
                    "favorites" -> R.string.no_favorites_yet
                    "" -> R.string.no_unfiled_videos
                    else -> R.string.folder_is_empty
                }
                Column(Modifier.fillMaxWidth().padding(24.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(stringResource(message), color = MaterialTheme.colorScheme.onSurfaceVariant)
                    TextButton({ choose("all") }) { Text(stringResource(R.string.view_all_videos)) }
                }
            }
            itemsIndexed(ordered, key = { _, item -> item.collectionId }) { index, item ->
                Box(Modifier.animateItem().shelfInsets(index, columns)) {
                    ShelfCard(store, grid, item, episodes, move, remove)
                }
            }
            itemsIndexed(grid.emptySeries, key = { _, item -> item.s("id") }) { index, item ->
                Box(Modifier.animateItem().shelfInsets(index + ordered.size, columns)) {
                    EmptySeriesCard(store, item, aspectRatio = 1.6f) { episodes(item.s("id")) }
                }
            }
        }
    }
}

private fun Modifier.shelfInsets(index: Int, columns: Int): Modifier {
    val column = index % columns
    // Full-width hero, equal tile widths, 16 dp outer margins and 12 dp between tiles.
    val step = (16.dp * 2 - 12.dp) / columns
    return padding(start = 16.dp - step * column, end = 16.dp - step * (columns - 1 - column), bottom = 10.dp)
}

@Composable
private fun FeaturedVideo(
    store: LibraryStore, contents: LibraryContents, pager: PagerState, height: Dp, actions: @Composable () -> Unit,
    episodes: (String) -> Unit, move: (String) -> Unit, remove: (String) -> Unit,
) {
    val items = contents.featured
    val video = items[pager.currentPage.coerceAtMost(items.lastIndex)]
    val id = video.s("id")
    val colors = MaterialTheme.colorScheme
    val background = colors.background
    val type = MaterialTheme.typography
    Column {
        Box(Modifier.fillMaxWidth().height(height)) {
            HorizontalPager(pager, Modifier.fillMaxSize(), key = { items[it].collectionId }) { page ->
                val item = items[page]
                val origin = remember(item) { CoverOrigin() }
                Box(Modifier.fillMaxSize().clickable(onClickLabel = stringResource(R.string.play)) {
                    val duration = item.optLong("duration")
                    val target = if (duration > 0 && item.optLong("position") >= duration) {
                        RowData(item.toString()).put("position", 0L)
                    } else item
                    store.openMedia(target, origin)
                }.semantics { contentDescription = item.displayTitle }) {
                    VideoCover(store, contents.coverFor(item), Modifier.matchParentSize(), featured = true, origin = origin)
                    if (item.isEpisode) SeriesArtwork(store, item.collectionId, Modifier.matchParentSize(), featured = true)
                }
            }
            Box(Modifier.matchParentSize().background(Brush.verticalGradient(
                0f to background.copy(alpha = .96f), .16f to background.copy(alpha = .64f),
                .38f to Color.Transparent,
                .76f to Color.Transparent, 1f to background,
            )))
            Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 6.dp, top = 4.dp),
                verticalAlignment = Alignment.CenterVertically) {
                KotoliaLogo(Modifier.height(36.dp))
                Text("Kotolia", Modifier.padding(start = 4.dp).weight(1f), style = type.titleLarge,
                    fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                actions()
            }
            if (items.size > 1) Canvas(Modifier.align(Alignment.BottomCenter).padding(bottom = 8.dp)
                .size(width = 14.dp * items.size, height = 6.dp)) {
                val step = size.width / items.size
                fun point(index: Float) = Offset((index + .5f) * step, center.y)
                repeat(items.size) {
                    drawCircle(colors.onSurface.copy(alpha = .25f), size.height / 2, point(it.toFloat()))
                }
                val position = (pager.currentPage + pager.currentPageOffsetFraction).coerceIn(0f, items.lastIndex.toFloat())
                val stretch = .5f - kotlin.math.abs(position % 1f - .5f)
                if (stretch == 0f) drawCircle(colors.onSurface, size.height / 2, point(position))
                else drawLine(colors.onSurface, point(position - stretch), point(position + stretch),
                    strokeWidth = size.height, cap = StrokeCap.Round)
            }
        }
        Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
            Row(Modifier.widthIn(max = 760.dp).padding(start = 16.dp, top = 4.dp, end = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(video.displayTitle, Modifier.weight(1f, fill = false).semantics { heading() },
                            style = type.headlineMedium, fontWeight = FontWeight.Bold, maxLines = 2, overflow = TextOverflow.Ellipsis)
                        if (video.optInt("tracks") > 0) Icon(Icons.Rounded.ClosedCaption, stringResource(R.string.subtitles),
                            Modifier.size(19.dp), tint = colors.onSurfaceVariant)
                    }
                    if (video.isEpisode) Text(stringResource(R.string.library_episode, video.optInt("episode", 1)),
                        style = type.bodyMedium, color = colors.onSurfaceVariant)
                }
                FavoriteButton(store, video)
                if (video.isEpisode) IconButton({ episodes(video.collectionId) }) {
                    Icon(Icons.AutoMirrored.Rounded.PlaylistPlay, stringResource(R.string.library_episodes))
                } else key(id) { VideoMenu(store, video, { move(id) }, { remove(id) }) }
            }
        }
    }
}

@Composable
private fun LibraryControls(
    choices: List<CollectionChoice>, folder: String, choose: (String) -> Unit,
    sort: LibrarySort, modifier: Modifier, onSort: (LibrarySort) -> Unit,
) {
    var filtering by remember { mutableStateOf(false) }
    var sorting by remember { mutableStateOf(false) }
    val title = choices.firstOrNull { it.id == folder && folder != "all" }?.title ?: stringResource(R.string.video_library)
    val colors = MaterialTheme.colorScheme
    val type = MaterialTheme.typography
    Row(modifier.fillMaxWidth().padding(top = 10.dp, bottom = 5.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.weight(1f)) {
            Row(Modifier.heightIn(min = 48.dp).clickable(onClickLabel = stringResource(R.string.filter_library)) {
                filtering = true
            }, verticalAlignment = Alignment.CenterVertically) {
                Text(title, Modifier.weight(1f, fill = false).semantics { heading() }, style = type.titleLarge,
                    fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Icon(Icons.Rounded.KeyboardArrowDown, null, Modifier.size(22.dp), tint = colors.onSurfaceVariant)
            }
            DropdownMenu(filtering, { filtering = false }, shape = MaterialTheme.shapes.medium,
                containerColor = colors.surface) {
                choices.forEach { choice ->
                    DropdownMenuItem(
                        text = { Text(choice.title, maxLines = 2, overflow = TextOverflow.Ellipsis) },
                        leadingIcon = { Icon(choice.icon, null) },
                        trailingIcon = { if (choice.id == folder) Icon(Icons.Rounded.Check, null, tint = colors.primary) },
                        onClick = { filtering = false; choose(choice.id) },
                    )
                }
            }
        }
        Box {
            Row(Modifier.sizeIn(minWidth = 48.dp, minHeight = 48.dp)
                .clickable(onClickLabel = stringResource(R.string.library_sort)) { sorting = true },
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp, Alignment.End)) {
                val label = stringResource(sort.label)
                val large = LocalDensity.current.fontScale > 1.5f
                if (!large) Text(label, color = colors.primary, style = type.labelLarge)
                Icon(Icons.Rounded.SwapVert, if (large) label else null, Modifier.size(18.dp), tint = colors.primary)
            }
            DropdownMenu(sorting, { sorting = false }, shape = MaterialTheme.shapes.medium,
                containerColor = colors.surface) {
                LibrarySort.entries.forEach { option ->
                    DropdownMenuItem(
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
private fun ShelfCard(
    store: LibraryStore, grid: LibraryContents, video: RowData, episodes: (String) -> Unit,
    move: (String) -> Unit, remove: (String) -> Unit,
) {
    val id = video.s("id")
    val menu = remember(id) { mutableStateOf(false) }
    val origin = remember(id) { CoverOrigin() }
    val open = { if (video.isEpisode) episodes(video.collectionId) else store.openMedia(video, origin) }
    val interaction = if (video.isEpisode) {
        Modifier.clickable(onClickLabel = stringResource(R.string.library_episodes), onClick = open)
    } else {
        Modifier.combinedClickable(onClickLabel = stringResource(R.string.play), onClick = open,
            onLongClickLabel = stringResource(R.string.video_actions, video.displayTitle),
            onLongClick = { menu.value = true })
    }
    Column(Modifier.fillMaxWidth().then(interaction)) {
        Box(Modifier.fillMaxWidth().aspectRatio(1.6f)) {
            VideoCover(store, grid.coverFor(video), Modifier.matchParentSize(), origin = origin)
            if (video.isEpisode) {
                SeriesArtwork(store, video.collectionId, Modifier.matchParentSize())
                Row(Modifier.align(Alignment.BottomEnd).padding(7.dp).background(Color.Black.copy(.7f), CircleShape)
                    .padding(horizontal = 7.dp, vertical = 4.dp),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    Icon(Icons.Rounded.VideoLibrary, stringResource(R.string.library_episodes),
                        Modifier.size(14.dp), tint = Color.White)
                    Text(grid.episodes[video.collectionId].orEmpty().size.toString(), color = Color.White,
                        style = MaterialTheme.typography.labelMedium)
                }
            }
        }
        Row(Modifier.heightIn(min = 48.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(video.displayTitle, Modifier.weight(1f), style = MaterialTheme.typography.titleSmall,
                fontWeight = FontWeight.SemiBold, maxLines = 2, overflow = TextOverflow.Ellipsis)
            if (!video.isEpisode) CompositionLocalProvider(LocalContentColor provides MaterialTheme.colorScheme.onSurfaceVariant) {
                VideoMenu(store, video, { move(id) }, { remove(id) }, menu)
            }
        }
    }
}
