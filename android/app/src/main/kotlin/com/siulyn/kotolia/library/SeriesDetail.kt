package com.siulyn.kotolia.library

import com.siulyn.kotolia.core.CoreCommand
import androidx.compose.foundation.*
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.DriveFileMove
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.shared.*

private enum class SeriesEdit { Add, Rename, Reorder, Move, Dissolve }

@Composable
internal fun EmptySeriesCard(store: LibraryStore, series: RowData, open: () -> Unit) {
    val press = remember { MutableInteractionSource() }
    Column(Modifier.fillMaxWidth().pressScale(press).clickable(press, null, onClick = open)) {
        Box(Modifier.fillMaxWidth().aspectRatio(1.6f).clip(RoundedCornerShape(14.dp))) {
            TitleCover(series.s("title"))
            SeriesArtwork(store, series.s("id"), Modifier.matchParentSize())
        }
        Text(series.s("title"), Modifier.padding(top = 9.dp, start = 2.dp), style = MaterialTheme.typography.titleSmall,
            maxLines = 1, overflow = TextOverflow.Ellipsis)
        Text(stringResource(R.string.series_empty), Modifier.padding(top = 3.dp, start = 2.dp), style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
internal fun SeriesDetail(store: LibraryStore, series: RowData, close: () -> Unit, remove: (String) -> Unit) {
    val id = series.s("id")
    val episodes = remember(store.state, id) { episodesFor(store.media, id) }
    val chooseCover = rememberCoverPicker(store, id)
    var more by remember { mutableStateOf(false) }
    var editing by rememberSaveable(id) { mutableStateOf<SeriesEdit?>(null) }
    fun edit(mode: SeriesEdit?) {
        more = false
        editing = mode
    }
    // Resume the episode in progress, or start with the first one not finished.
    val current = episodes.filter { it.optLong("position").let { at -> at > 0 && at < it.optLong("duration") } }.maxByOrNull { it.optLong("playedOrder") }
        ?: episodes.firstOrNull { it.optLong("duration") <= 0 || it.optLong("position") < it.optLong("duration") } ?: episodes.firstOrNull()
    val cover = episodes.firstOrNull { it.s("id") == series.s("coverId") } ?: episodes.firstOrNull()
    val ambient = if (cover == null) Ambient.Default else rememberAmbient(store, cover)
    val page = ambient.page()
    val list = rememberLazyListState()
    val status = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    val covered by remember { derivedStateOf { list.firstVisibleItemIndex == 0 } }
    val edges = pageEdges()
    BoxWithConstraints(Modifier.fillMaxSize().background(page)) {
        val height = (maxHeight * .46f).coerceIn(230.dp, 460.dp)
        LazyColumn(Modifier.fillMaxSize(), list, contentPadding = PaddingValues(start = edges.start, end = edges.end, bottom = LocalDockInset.current + 16.dp)) {
            item("hero") {
                Box(Modifier.bleed(edges).fillMaxWidth().height(height).clipToBounds()) {
                    Box(Modifier.matchParentSize().graphicsLayer {
                        translationY = if (list.firstVisibleItemIndex == 0) list.firstVisibleItemScrollOffset * .4f else 0f
                    }) {
                        if (cover != null) VideoCover(store, cover, Modifier.matchParentSize(), featured = true) else TitleCover(series.s("title"))
                        SeriesArtwork(store, id, Modifier.matchParentSize(), featured = true)
                    }
                    Box(Modifier.matchParentSize().background(Brush.verticalGradient(0f to ambient.shade.copy(.55f), .3f to ambient.shade.copy(0f),
                        .4f to ambient.shade.copy(0f), .72f to ambient.shade.copy(.78f), 1f to ambient.shade)))
                    Column(Modifier.align(Alignment.BottomStart).within(edges).fillMaxWidth().padding(horizontal = 20.dp).padding(bottom = 34.dp),
                        verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        Text(series.s("title"), Modifier.semantics { heading() }, color = Color.White,
                            style = MaterialTheme.typography.displaySmall, maxLines = 2, overflow = TextOverflow.Ellipsis)
                        Text(if (episodes.isEmpty()) stringResource(R.string.series_empty)
                            else pluralStringResource(R.plurals.series_count, episodes.size, episodes.size),
                            color = Color.White.copy(.82f), style = MaterialTheme.typography.bodyMedium)
                        Button({ if (current == null) edit(SeriesEdit.Add) else store.openMedia(current) }, Modifier.heightIn(min = 50.dp),
                            colors = ButtonDefaults.buttonColors(Color.White, Color(0xFF06182E)), contentPadding = PaddingValues(start = 18.dp, end = 24.dp)) {
                            Icon(if (current == null) Icons.Rounded.Add else Icons.Rounded.PlayArrow, null, Modifier.size(26.dp))
                            Spacer(Modifier.width(6.dp))
                            Text(if (current == null) stringResource(R.string.series_add_episodes)
                                else stringResource(if (current.optLong("position") > 0) R.string.stage_resume else R.string.play) + "  " +
                                    stringResource(R.string.library_episode, current.optInt("episode", 1)),
                                style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
                        }
                    }
                    Box(Modifier.align(Alignment.BottomCenter).fillMaxWidth().height(20.dp)
                        .background(page, RoundedCornerShape(topStart = 20.dp, topEnd = 20.dp)))
                }
            }
            items(episodes, key = { it.s("id") }) { video ->
                Box(Modifier.animateItem()) { LibraryVideoRow(store, video, { remove(video.s("id")) }) }
            }
        }
        StatusBarOnPicture(covered)
        Box(Modifier.fillMaxWidth().background(if (covered) Color.Transparent else page).padding(top = status).within(edges)) {
            CompositionLocalProvider(LocalContentColor provides if (covered) Color.White else MaterialTheme.colorScheme.onBackground) {
                Row(Modifier.padding(horizontal = 6.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                    IconButton(close) { Icon(Icons.AutoMirrored.Rounded.ArrowBack, stringResource(R.string.back)) }
                    Text(if (covered) "" else series.s("title"), Modifier.weight(1f), maxLines = 1,
                        overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.titleLarge)
                    FavoriteButton(store, series, series = true)
                    IconButton({ edit(SeriesEdit.Add) }) { Icon(Icons.Rounded.Add, stringResource(R.string.series_add_episodes)) }
                    Box {
                        IconButton({ more = true }) { Icon(Icons.Rounded.MoreHoriz, stringResource(R.string.series_details)) }
                        PopMenu(more, { more = false }) {
                            PopMenuItem({ Text(stringResource(R.string.rename)) }, { edit(SeriesEdit.Rename) }, leadingIcon = { Icon(Icons.Rounded.Edit, null) })
                            PopMenuItem({ Text(stringResource(R.string.series_photo)) }, { more = false; chooseCover() },
                                leadingIcon = { Icon(Icons.Rounded.Photo, null) })
                            if (id in store.seriesArtwork) PopMenuItem({ Text(stringResource(R.string.series_photo_reset)) },
                                { more = false; store.updateCover(id, null) }, leadingIcon = { Icon(Icons.Rounded.Restore, null) })
                            if (episodes.size > 1) PopMenuItem({ Text(stringResource(R.string.series_reorder)) }, { edit(SeriesEdit.Reorder) },
                                leadingIcon = { Icon(Icons.Rounded.SwapVert, null) })
                            PopMenuItem({ Text(stringResource(R.string.move_to_folder)) }, { edit(SeriesEdit.Move) },
                                leadingIcon = { Icon(Icons.AutoMirrored.Rounded.DriveFileMove, null) })
                            PopMenuDivider()
                            val danger = MaterialTheme.colorScheme.error
                            PopMenuItem({ Text(stringResource(R.string.series_dissolve), color = danger) }, { edit(SeriesEdit.Dissolve) },
                                leadingIcon = { Icon(Icons.Rounded.LinkOff, null, tint = danger) })
                        }
                    }
                }
            }
        }
    }
    val dismiss = { edit(null) }
    when (editing) {
        SeriesEdit.Add -> BatchEpisodes(store, series, episodes, dismiss)
        SeriesEdit.Rename -> SeriesNameDialog(store, dismiss, editing = series)
        SeriesEdit.Reorder -> ReorderEpisodes(store, id, episodes, dismiss)
        SeriesEdit.Move -> FolderPicker(store.state.folders, series.s("folder"), dismiss) { folder ->
            dismiss()
            store.change(CoreCommand.Series.move(id, folder))
        }
        SeriesEdit.Dissolve -> Confirm(
            stringResource(R.string.series_dissolve_title), stringResource(R.string.series_dissolve_hint),
            stringResource(R.string.series_dissolve), dismiss,
        ) { store.change(CoreCommand.Series.dissolve(id)) }
        null -> Unit
    }
}
