package com.siulyn.kotolia.playback

import com.siulyn.kotolia.core.MediaRecord
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.library.FavoriteButton
import com.siulyn.kotolia.library.episodesFor
import com.siulyn.kotolia.library.collectionId
import com.siulyn.kotolia.library.isEpisode
import com.siulyn.kotolia.library.openMedia
import com.siulyn.kotolia.shared.PopMenu

@Composable
internal fun PlayerEpisodes(store: LibraryStore, media: MediaRecord, options: PlayerOptions) {
    if (!media.row.isEpisode) return
    val episodes = remember(store.state, media) {
        episodesFor(store.media, media.row.collectionId)
    }
    val index = episodes.indexOfFirst { it.s("id") == media.id }
    if (episodes.size < 2 || index < 0) return
    var choosing by remember { mutableStateOf(false) }
    fun play(item: RowData) {
        choosing = false
        options.drawer = false
        store.openMedia(item)
    }
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
        IconButton({ play(episodes[index - 1]) }, Modifier.testTag("player.previous"), enabled = index > 0) {
            Icon(Icons.Rounded.SkipPrevious, stringResource(R.string.previous_episode))
        }
        Box {
            TextButton({ choosing = true }, Modifier.testTag("player.episodes")) {
                Text(stringResource(R.string.library_episode, media.episode))
                Icon(Icons.Rounded.GridView, stringResource(R.string.library_episodes))
            }
            val columns = episodes.size.coerceAtMost(5)
            PopMenu(choosing, { choosing = false },
                Modifier.width((columns * 52 + 12).dp).heightIn(max = 296.dp)) {
                if (choosing) EpisodeGrid(episodes, index, columns) { item ->
                    if (item.s("id") == media.id) choosing = false else play(item)
                }
            }
        }
        IconButton({ play(episodes[index + 1]) }, Modifier.testTag("player.next"), enabled = index < episodes.lastIndex) {
            Icon(Icons.Rounded.SkipNext, stringResource(R.string.next_episode))
        }
    }
}

@Composable
internal fun PlayerFavorite(store: LibraryStore, media: MediaRecord) {
    val current = remember(store.state, media) {
        store.media.firstOrNull { it.s("id") == media.id } ?: media.row
    }
    FavoriteButton(store, current)
}

private const val pageSize = 20

@Composable
private fun EpisodeGrid(episodes: List<RowData>, index: Int, columns: Int, choose: (RowData) -> Unit) {
    var page by remember(index, episodes.size) { mutableIntStateOf(index / pageSize) }
    val start = page * pageSize
    val colors = MaterialTheme.colorScheme
    if (episodes.size > pageSize) {
        val ranges = rememberLazyListState(initialFirstVisibleItemIndex = page)
        LazyRow(state = ranges, modifier = Modifier.fillMaxWidth(),
            contentPadding = PaddingValues(horizontal = 8.dp), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            items((episodes.size + pageSize - 1) / pageSize) { i ->
                val first = episodes[i * pageSize].optInt("episode")
                val last = episodes[minOf((i + 1) * pageSize, episodes.size) - 1].optInt("episode")
                TextButton({ page = i }, modifier = Modifier.semantics { selected = page == i }) {
                    Text(if (first == last) "$first" else "$first–$last",
                        color = if (page == i) colors.primary else colors.onSurfaceVariant)
                }
            }
        }
    }
    val end = minOf(start + pageSize, episodes.size)
    for (row in start until end step columns) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            for (cell in row until minOf(row + columns, end)) {
                val item = episodes[cell]
                val number = item.optInt("episode")
                val label = stringResource(R.string.library_episode, number)
                val active = cell == index
                Surface(
                    onClick = { choose(item) }, shape = RoundedCornerShape(12.dp),
                    color = if (active) colors.primary else colors.surfaceContainerHigh,
                    contentColor = if (active) colors.onPrimary else colors.onSurface,
                    modifier = Modifier.weight(1f).height(48.dp).padding(vertical = 2.dp)
                        .semantics { selected = active; contentDescription = label },
                ) {
                    Box(contentAlignment = Alignment.Center) {
                        Text(number.toString(), style = MaterialTheme.typography.labelLarge, maxLines = 1)
                    }
                }
            }
            repeat((row + columns - end).coerceAtLeast(0)) { Spacer(Modifier.weight(1f)) }
        }
    }
}
