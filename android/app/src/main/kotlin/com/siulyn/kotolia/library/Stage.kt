package com.siulyn.kotolia.library

import com.siulyn.kotolia.core.CoreCommand
import com.siulyn.kotolia.core.MediaRecord
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.PagerState
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.PlaylistPlay
import androidx.compose.material.icons.rounded.Info
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.*
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.shared.Ambient
import com.siulyn.kotolia.shared.clock
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import kotlin.math.abs

private val RowData.watched: Float
    get() = optLong("duration").let { if (it > 0) (optLong("position").toFloat() / it).coerceIn(0f, 1f) else 0f }

/** The line that was on screen when playback stopped, in both languages. */
@Composable
private fun rememberLastLine(store: LibraryStore, video: RowData): Pair<String, String>? {
    val id = video.s("id")
    val at = video.optLong("position")
    val line by produceState<Pair<String, String>?>(null, id, at, MediaRecord(video).subtitleVersionCount) {
        value = null
        if (MediaRecord(video).subtitleVersionCount == 0 || at <= 0) return@produceState
        value = try {
            val view = store.request(CoreCommand.Subtitles.studio(id, store.target))
            val time = at - view.optLong("offset")
            view.list("rows").lastOrNull { it.optLong("start") <= time }
                ?.let { it.s("translation") to it.s("text") }?.takeIf { it.first.isNotBlank() || it.second.isNotBlank() }
        } catch (e: CancellationException) { throw e }
        catch (_: Exception) { null }
    }
    return line
}

/** One film fills the screen. Its colours, title and controls follow the finger from page to page. */
@Composable
internal fun Stage(
    store: LibraryStore, contents: LibraryContents, pager: PagerState, height: Dp, tone: () -> Ambient,
    page: () -> Color, scrolled: () -> Int, bar: @Composable () -> Unit,
    episodes: (String) -> Unit, move: (String) -> Unit, remove: (String) -> Unit,
    remote: (server: String, title: RowData, play: Boolean) -> Unit,
) {
    val items = contents.featured
    val video = items[pager.currentPage.coerceIn(items.indices)]
    val scope = rememberCoroutineScope()
    val short = height < 380.dp
    fun play(shown: RowData, origin: CoverOrigin?) {
        shown.remoteTitle?.let { return remote(shown.serverId.orEmpty(), it, true) }
        val item = store.media.find { it.s("id") == shown.s("id") } ?: shown
        val finished = item.optLong("duration").let { it > 0 && item.optLong("position") >= it }
        store.openMedia(if (finished) RowData(item.toString()).put("position", 0L) else item, origin)
    }
    val origins = remember(items) { items.map { CoverOrigin() } }
    val edges = pageEdges()
    Box(Modifier.bleed(edges).fillMaxWidth().height(height).clipToBounds()) {
        HorizontalPager(pager, Modifier.fillMaxSize(), key = { items[it].collectionId }, beyondViewportPageCount = 1) { index ->
            val item = items[index]
            Box(Modifier.fillMaxSize().clipToBounds()
                .clickable(remember { androidx.compose.foundation.interaction.MutableInteractionSource() }, null,
                    onClickLabel = stringResource(R.string.play)) { play(item, origins[index]) }
                .semantics { contentDescription = item.displayTitle }) {
                Box(Modifier.fillMaxSize().graphicsLayer {
                    // The picture lags behind its frame, as if seen through a window.
                    translationX = (pager.currentPage - index + pager.currentPageOffsetFraction) * size.width * .32f
                    translationY = scrolled() * .38f
                }) {
                    VideoCover(store, contents.coverFor(item), Modifier.matchParentSize(), featured = true, origin = origins[index])
                    if (item.isEpisode) SeriesArtwork(store, item.collectionId, Modifier.matchParentSize(), featured = true)
                }
            }
        }
        Box(Modifier.matchParentSize().drawBehind {
            val shade = tone().shade
            drawRect(Brush.verticalGradient(0f to shade.copy(.62f), .24f to shade.copy(0f)))
            drawRect(Brush.verticalGradient(.34f to shade.copy(0f), .66f to shade.copy(.72f), .9f to shade))
        })
        Box(Modifier.within(edges)) { bar() }
        Column(Modifier.align(Alignment.BottomStart).within(edges).fillMaxWidth().padding(horizontal = 20.dp).padding(bottom = if (short) 25.dp else 34.dp),
            verticalArrangement = Arrangement.spacedBy(if (short) 8.dp else 14.dp)) {
            Column(Modifier.widthIn(max = 640.dp).graphicsLayer {
                val shift = pager.currentPageOffsetFraction
                alpha = (1f - abs(shift) * 2.2f).coerceIn(0f, 1f)
                translationX = -shift * 90.dp.toPx()
            }, verticalArrangement = Arrangement.spacedBy(if (short) 6.dp else 10.dp)) {
                if (!short) rememberLastLine(store, video)?.let { (translation, text) -> LastLine(translation, text) }
                Text(video.displayTitle, Modifier.semantics { heading() }, color = Color.White,
                    style = MaterialTheme.typography.displaySmall, maxLines = if (short) 1 else 2, overflow = TextOverflow.Ellipsis)
                StageDetail(store, video)
                val start = { play(video, origins[pager.currentPage.coerceIn(items.indices)]) }
                val title = video.remoteTitle
                if (title == null) StageControls(store, video, start, episodes, move, remove)
                else RemoteControls(title, start, store.remote.named(video.serverId)?.isCatalog == true) { remote(video.serverId.orEmpty(), title, false) }
            }
            if (items.size > 1 && !short) Filmstrip(store, contents, pager.targetPage) {
                scope.launch { pager.animateScrollToPage(it) }
            }
        }
        // The shelf rises over the foot of the screen.
        Box(Modifier.align(Alignment.BottomCenter).fillMaxWidth().height(20.dp)
            .clip(RoundedCornerShape(topStart = 20.dp, topEnd = 20.dp)).drawBehind { drawRect(page()) })
    }
}

@Composable
private fun LastLine(translation: String, text: String) {
    Column(Modifier.background(Color.Black.copy(.42f), RoundedCornerShape(8.dp)).padding(horizontal = 10.dp, vertical = 6.dp)) {
        val main = translation.ifBlank { text }
        Text(main, color = Color.White, style = MaterialTheme.typography.titleMedium, maxLines = 2, overflow = TextOverflow.Ellipsis)
        if (translation.isNotBlank() && text.isNotBlank()) Text(text, color = Color.White.copy(.76f),
            style = MaterialTheme.typography.bodySmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
private fun StageDetail(store: LibraryStore, video: RowData) {
    val left = video.optLong("duration") - video.optLong("position")
    val time = when {
        video.watched > 0f && video.watched < 1f -> stringResource(R.string.stage_left, clock(left))
        video.optLong("duration") > 0 -> clock(video.optLong("duration"))
        else -> null
    }
    Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) {
        val style = MaterialTheme.typography.bodyMedium
        val ink = Color.White.copy(.82f)
        if (video.isEpisode) Text(stringResource(R.string.library_episode, video.optInt("episode", 1)), color = ink, style = style)
        val detail = time ?: video.remoteTitle?.titleDetail
        if (!detail.isNullOrEmpty()) Text(detail, color = ink, style = style)
        SourceLabel(store, video, ink)
    }
}

@Composable
private fun StageButton(icon: androidx.compose.ui.graphics.vector.ImageVector, label: String, click: () -> Unit) {
    Button(click, Modifier.heightIn(min = 50.dp), shape = CircleShape,
        colors = ButtonDefaults.buttonColors(Color.White, Color(0xFF06182E)),
        contentPadding = PaddingValues(start = 18.dp, end = 24.dp)) {
        Icon(icon, null, Modifier.size(26.dp))
        Spacer(Modifier.width(6.dp))
        Text(label, fontWeight = FontWeight.Bold, style = MaterialTheme.typography.titleMedium)
    }
}

/** A show opens its episodes. A film plays, with its synopsis one tap away. */
@Composable
private fun RemoteControls(title: RowData, open: () -> Unit, described: Boolean, inspect: () -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        if (title.optBoolean("Folder"))
            StageButton(Icons.AutoMirrored.Rounded.PlaylistPlay, stringResource(R.string.library_episodes), open)
        else {
            StageButton(Icons.Rounded.PlayArrow, stringResource(R.string.play), open)
            if (described) CompositionLocalProvider(LocalContentColor provides Color.White) {
                IconButton(inspect, Modifier.background(Color.White.copy(.16f), CircleShape)) {
                    Icon(Icons.Rounded.Info, stringResource(R.string.film_details))
                }
            }
        }
    }
}

@Composable
private fun StageControls(
    store: LibraryStore, video: RowData, play: () -> Unit,
    episodes: (String) -> Unit, move: (String) -> Unit, remove: (String) -> Unit,
) {
    val id = video.s("id")
    val resume = video.watched > 0f && video.watched < 1f
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        StageButton(Icons.Rounded.PlayArrow, stringResource(if (resume) R.string.stage_resume else R.string.play), play)
        CompositionLocalProvider(LocalContentColor provides Color.White) {
            val round = Modifier.background(Color.White.copy(.16f), CircleShape)
            Box(round) { FavoriteButton(store, video) }
            Box(round) {
                if (video.isEpisode) IconButton({ episodes(video.collectionId) }) {
                    Icon(Icons.AutoMirrored.Rounded.PlaylistPlay, stringResource(R.string.library_episodes))
                } else key(id) { VideoMenu(store, video, { move(id) }, { remove(id) }) }
            }
        }
    }
}

/** Frames of what is up next replace page dots and show how far each film has been watched. */
@Composable
private fun Filmstrip(store: LibraryStore, contents: LibraryContents, current: Int, select: (Int) -> Unit) {
    val coral = Color(0xFFFF9A85)
    Row(Modifier.selectableGroup().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp),
        verticalAlignment = Alignment.CenterVertically) {
        contents.featured.forEachIndexed { index, item ->
            val active = index == current
            val width by animateDpAsState(if (active) 86.dp else 50.dp, spring(.8f, 420f), label = "Frame")
            Box(Modifier.size(width, 40.dp).clip(RoundedCornerShape(9.dp))
                .clickable(role = androidx.compose.ui.semantics.Role.Tab) { select(index) }
                .semantics { selected = active; contentDescription = item.displayTitle }) {
                VideoCover(store, contents.coverFor(item), Modifier.matchParentSize())
                if (!active) Box(Modifier.matchParentSize().background(Color.Black.copy(.34f)))
                if (item.watched > 0f) Box(Modifier.align(Alignment.BottomStart).padding(5.dp).fillMaxWidth().height(3.dp)
                    .background(Color.White.copy(.4f), CircleShape)) {
                    Box(Modifier.fillMaxWidth(item.watched).fillMaxHeight().background(coral, CircleShape))
                }
            }
        }
    }
}
