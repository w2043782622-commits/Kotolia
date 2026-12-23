package com.siulyn.kotolia.library

import androidx.compose.animation.*
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.*
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.*
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.shared.*
import kotlinx.coroutines.launch

/** A show on a media server. Each season brings its own picture, and the page takes its colour. */
@Composable
internal fun ShowPage(store: LibraryStore, show: RemoteShow, close: () -> Unit) {
    val scope = rememberCoroutineScope()
    LaunchedEffect(show, show.chosen) { show.load() }
    val seasons = show.seasons
    val season = show.season
    val episodes = season?.episodes.orEmpty()
    val local = remember(store.state) { store.media.filter { it.serverId == show.server.id }.associateBy { it.s("url") } }
    val watched = { item: RowData -> watchedPart(item, local[item.s("Source")]) }
    val next = nextEpisode(episodes, watched)
    val parts = remember(episodes.size) { episodeParts(episodes.size) }
    val part = season?.part?.takeIf { it in parts } ?: parts.find { episodes.indexOf(next) in it } ?: parts.first()
    // A season without a wide picture keeps the show's own.
    val scene = remember(season) {
        val backdrop = season?.row?.s("Backdrop").orEmpty().ifEmpty { show.row.widePicture }
        standIn(show.server, show.row).put("poster", backdrop)
    }
    val ambient = rememberAmbient(store, scene)
    val page by animateColorAsState(ambient.page(), tween(500), label = "Page")
    val shade by animateColorAsState(ambient.shade, tween(500), label = "Shade")
    val grid = show.grid
    val status = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    fun play(item: RowData) {
        show.remember()
        local[item.s("Source")]?.let { store.openMedia(it) }
            ?: store.openRemote(item.namedEpisode(show.row.s("Title")), RemoteMedia.cachedPoster(show.server, item.s("Poster")))
    }
    val edges = pageEdges()
    BoxWithConstraints(Modifier.fillMaxSize().background(page)) {
        val height = (maxHeight * .58f).coerceIn(300.dp, 620.dp)
        val columns = ((maxWidth - edges.width) / 380.dp).toInt().coerceIn(1, 3)
        val density = LocalDensity.current
        val barAt = with(density) { (height - status - 76.dp).roundToPx() }
        val covered by remember(barAt) { derivedStateOf { grid.firstVisibleItemIndex == 0 && grid.firstVisibleItemScrollOffset < barAt } }
        val whole: LazyGridItemSpanScope.() -> GridItemSpan = { GridItemSpan(maxLineSpan) }
        LazyVerticalGrid(GridCells.Fixed(columns), Modifier.fillMaxSize(), grid, contentPadding = PaddingValues(start = edges.start, end = edges.end, bottom = LocalDockInset.current + 24.dp)) {
            item("hero", span = whole) {
                Box(Modifier.bleed(edges).fillMaxWidth().height(height).clipToBounds()) {
                    Box(Modifier.matchParentSize().graphicsLayer {
                        translationY = if (grid.firstVisibleItemIndex == 0) grid.firstVisibleItemScrollOffset * .4f else 0f
                    }) {
                        AnimatedContent(scene, Modifier.matchParentSize(), transitionSpec = {
                            (fadeIn(tween(520)) + scaleIn(tween(700, easing = Motion.Settle), 1.06f)).togetherWith(fadeOut(tween(520)))
                        }, contentKey = { it.s("poster") }, label = "Season") { VideoCover(store, it, Modifier.fillMaxSize(), featured = true) }
                    }
                    Box(Modifier.matchParentSize().background(Brush.verticalGradient(0f to shade.copy(.5f), .22f to shade.copy(0f),
                        .36f to shade.copy(0f), .68f to shade.copy(.78f), .92f to shade)))
                    ShowTitle(show, next, watched, ::play, Modifier.align(Alignment.BottomStart).within(edges).graphicsLayer {
                        // The words leave before they reach the status bar.
                        val gone = if (grid.firstVisibleItemIndex == 0) grid.firstVisibleItemScrollOffset / (size.height * .75f) else 1f
                        alpha = (1f - gone).coerceIn(0f, 1f)
                    })
                    Box(Modifier.align(Alignment.BottomCenter).fillMaxWidth().height(20.dp)
                        .background(page, RoundedCornerShape(topStart = 20.dp, topEnd = 20.dp)))
                }
            }
            if (seasons.orEmpty().size > 1) item("seasons", span = whole) {
                Seasons(store, show, seasons.orEmpty())
            }
            item("parts", span = whole) {
                EpisodeParts(episodes, parts, part, watched) { season?.part = it }
            }
            items(part.count(), key = { episodes[part.first + it].run { s("ID") + s("Source") } }) { index ->
                val item = episodes[part.first + index]
                EpisodeRow(store, show.server, item, watched(item), item === next, Modifier.animateItem()) { play(item) }
            }
            val failure = if (show.failure != 0) show.failure else season?.failure ?: 0
            if (failure != 0 || seasons == null || season?.episodes == null) item("status", span = whole) {
                Box(Modifier.fillMaxWidth().padding(vertical = 28.dp), contentAlignment = Alignment.Center) {
                    if (failure == 0) CircularProgressIndicator(color = MaterialTheme.colorScheme.onBackground)
                    else Column(horizontalAlignment = Alignment.CenterHorizontally) {
                        Text(stringResource(failure))
                        TextButton({ scope.launch { show.load() } }) { Text(stringResource(R.string.nas_retry)) }
                    }
                }
            } else if (episodes.isEmpty()) item("empty", span = whole) {
                Text(stringResource(R.string.network_storage_empty), Modifier.padding(20.dp), color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
        StatusBarOnPicture(covered)
        PictureBar(show.row.s("Title"), if (seasons.orEmpty().size > 1) season?.row?.s("Title").orEmpty() else "", covered, page, status, close)
    }
}

@Composable
private fun ShowTitle(show: RemoteShow, next: RowData?, watched: (RowData) -> Float, play: (RowData) -> Unit, modifier: Modifier) {
    var open by remember { mutableStateOf(false) }
    val seasons = show.seasons.orEmpty()
    Column(modifier.fillMaxWidth().widthIn(max = 680.dp).padding(horizontal = 20.dp).padding(bottom = 38.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(show.row.s("Title"), Modifier.semantics { heading() }, color = Color.White, maxLines = 2, overflow = TextOverflow.Ellipsis,
            style = MaterialTheme.typography.displayMedium, fontWeight = FontWeight.Black)
        Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            val style = MaterialTheme.typography.bodyMedium
            val ink = Color.White.copy(.82f)
            show.row.optInt("Year").takeIf { it > 0 }?.let { Text(it.toString(), color = ink, style = style) }
            if (seasons.size > 1) Text(pluralStringResource(R.plurals.show_seasons, seasons.size, seasons.size), color = ink, style = style)
            show.season?.episodes?.size?.takeIf { it > 0 }?.let { Text(pluralStringResource(R.plurals.series_count, it, it), color = ink, style = style) }
            Text(show.server.name, color = ink, style = style, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        val words = show.season?.row?.s("Overview").orEmpty().ifEmpty { show.row.s("Overview") }
        if (words.isNotEmpty()) Text(words, Modifier.animateContentSize(spring(.9f, 380f)).clickable(remember { MutableInteractionSource() }, null) { open = !open },
            color = Color.White.copy(.88f), style = MaterialTheme.typography.bodyMedium, maxLines = if (open) 9 else 2, overflow = TextOverflow.Ellipsis)
        if (next != null) Button({ play(next) }, Modifier.heightIn(min = 50.dp), shape = CircleShape,
            colors = ButtonDefaults.buttonColors(Color.White, Color(0xFF06182E)), contentPadding = PaddingValues(start = 18.dp, end = 24.dp)) {
            Icon(Icons.Rounded.PlayArrow, null, Modifier.size(26.dp))
            Spacer(Modifier.width(6.dp))
            val number = next.optInt("Episode")
            Text(stringResource(if (watched(next) in .01f..<.95f) R.string.stage_resume else R.string.play) +
                (if (number > 0) "  " + stringResource(R.string.library_episode, number) else ""),
                style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
        }
    }
}

/** The season being watched stands taller than its neighbours. */
@Composable
private fun Seasons(store: LibraryStore, show: RemoteShow, seasons: List<RemoteSeason>) {
    val state = rememberLazyListState()
    LaunchedEffect(show.chosen) { state.animateScrollToItem((show.chosen - 1).coerceAtLeast(0)) }
    LazyRow(Modifier.fillMaxWidth().height(204.dp).selectableGroup(), state, contentPadding = PaddingValues(horizontal = 20.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.Top) {
        itemsIndexed(seasons, key = { _, item -> item.row.s("ID") }) { index, item ->
            val active = index == show.chosen
            val width by animateDpAsState(if (active) 104.dp else 82.dp, spring(.72f, 380f), label = "Season width")
            val dim by animateFloatAsState(if (active) 0f else .3f, label = "Season dim")
            val press = remember { MutableInteractionSource() }
            Column(Modifier.width(width).pressScale(press).clickable(press, null, role = Role.Tab) { show.choose(index) }
                .semantics { selected = active }) {
                Box(Modifier.fillMaxWidth().aspectRatio(2f / 3f).clip(RoundedCornerShape(12.dp))) {
                    MiniCover(store, show.server, item.row)
                    Box(Modifier.matchParentSize().graphicsLayer { alpha = dim }.background(Color.Black))
                }
                val number = item.row.optInt("Season")
                Text(if (number > 0) stringResource(R.string.show_season, number) else item.row.s("Title"), Modifier.padding(top = 7.dp, start = 2.dp), maxLines = 1, overflow = TextOverflow.Ellipsis,
                    style = MaterialTheme.typography.labelLarge, fontWeight = if (active) FontWeight.Bold else FontWeight.Normal,
                    color = MaterialTheme.colorScheme.onBackground.copy(if (active) 1f else .66f))
            }
        }
    }
}

/** A long season is shown part by part. Parts that have been watched to the end step back. */
@Composable
private fun EpisodeParts(episodes: List<RowData>, parts: List<IntRange>, shown: IntRange, watched: (RowData) -> Float, choose: (IntRange) -> Unit) {
    if (parts.size < 2) return Spacer(Modifier.height(4.dp))
    val state = rememberLazyListState()
    val at = parts.indexOf(shown)
    LaunchedEffect(at, parts.size) { state.animateScrollToItem((at - 1).coerceAtLeast(0)) }
    val colors = MaterialTheme.colorScheme
    fun number(index: Int) = episodes[index].optInt("Episode").takeIf { it > 0 } ?: (index + 1)
    LazyRow(Modifier.fillMaxWidth().padding(top = 2.dp, bottom = 10.dp).selectableGroup(), state, contentPadding = PaddingValues(horizontal = 20.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        items(parts.size, key = { parts[it].first }) { index ->
            val part = parts[index]
            val active = part == shown
            val done = part.all { watched(episodes[it]) >= .95f }
            val fill by animateColorAsState(if (active) colors.onBackground else colors.onBackground.copy(.07f), tween(Motion.Emphasis), label = "Part")
            val ink by animateColorAsState(if (active) colors.background else colors.onBackground.copy(if (done) .5f else .9f), tween(Motion.Emphasis), label = "Part ink")
            val press = remember { MutableInteractionSource() }
            Row(Modifier.pressScale(press).heightIn(min = 44.dp).clip(CircleShape).background(fill)
                .clickable(press, null, role = Role.Tab) { choose(part) }.semantics { selected = active }.padding(horizontal = 18.dp),
                horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) {
                if (done) Icon(Icons.Rounded.Check, stringResource(R.string.show_watched), Modifier.size(16.dp), tint = ink)
                Text("${number(part.first)}–${number(part.last)}", color = ink, style = MaterialTheme.typography.labelLarge)
            }
        }
    }
}

@Composable
private fun EpisodeRow(store: LibraryStore, server: MediaServer, item: RowData, watched: Float, next: Boolean, modifier: Modifier, play: () -> Unit) {
    val press = remember { MutableInteractionSource() }
    val colors = MaterialTheme.colorScheme
    Row(modifier.fillMaxWidth().pressScale(press, .98f).clickable(press, null, onClick = play).padding(horizontal = 20.dp, vertical = 9.dp),
        horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.Top) {
        Box(Modifier.width(150.dp).aspectRatio(16f / 9f).clip(RoundedCornerShape(12.dp))) {
            MiniCover(store, server, item)
            if (watched >= .95f) Box(Modifier.align(Alignment.TopEnd).padding(7.dp).size(22.dp).background(Color.Black.copy(.55f), CircleShape),
                contentAlignment = Alignment.Center) { Icon(Icons.Rounded.Check, stringResource(R.string.show_watched), Modifier.size(15.dp), tint = Color.White) }
            else if (watched > 0f) WatchedBar(watched, Modifier.align(Alignment.BottomCenter).padding(7.dp))
        }
        Column(Modifier.weight(1f).padding(top = 1.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(item.s("Title"), style = MaterialTheme.typography.titleSmall, maxLines = 2, overflow = TextOverflow.Ellipsis,
                fontWeight = if (next) FontWeight.Bold else FontWeight.SemiBold)
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                val ink = colors.onSurfaceVariant
                val number = item.optInt("Episode")
                if (number > 0) Text(stringResource(R.string.library_episode, number), color = if (next) colors.primary else ink,
                    style = MaterialTheme.typography.bodySmall)
                if (item.optLong("Duration") > 0) Text(clock(item.optLong("Duration")), color = ink, style = MaterialTheme.typography.bodySmall)
            }
            if (item.s("Overview").isNotEmpty()) Text(item.s("Overview"), color = colors.onSurfaceVariant, maxLines = 2,
                overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodySmall)
        }
    }
}
