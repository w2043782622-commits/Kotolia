package com.siulyn.kotolia.library

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.shared.Confirm
import com.siulyn.kotolia.shared.FolderPicker

private enum class SeriesEdit { Add, Rename, Reorder, Move, Dissolve }

@Composable
internal fun EmptySeriesCard(store: LibraryStore, series: RowData, aspectRatio: Float = 16f / 9f, open: () -> Unit) {
    Column(Modifier.fillMaxWidth().clickable(onClick = open)) {
        Box(Modifier.fillMaxWidth().aspectRatio(aspectRatio)
            .background(MaterialTheme.colorScheme.surfaceVariant, RoundedCornerShape(14.dp))) {
            Icon(Icons.Rounded.VideoLibrary, null, Modifier.align(Alignment.Center),
                tint = MaterialTheme.colorScheme.onSurfaceVariant)
            SeriesArtwork(store, series.s("id"), Modifier.matchParentSize())
            Box(Modifier.align(Alignment.TopEnd)) { FavoriteButton(store, series, overlay = true, series = true) }
        }
        Text(series.s("title"), Modifier.padding(top = 8.dp), style = MaterialTheme.typography.titleSmall,
            maxLines = 2, overflow = TextOverflow.Ellipsis)
        Text(stringResource(R.string.series_empty), style = MaterialTheme.typography.bodySmall,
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
    Column(Modifier.fillMaxSize().padding(horizontal = 16.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            IconButton(close) { Icon(Icons.AutoMirrored.Rounded.ArrowBack, stringResource(R.string.back)) }
            Text(series.s("title"), Modifier.weight(1f), maxLines = 1,
                overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.titleLarge)
            FavoriteButton(store, series, series = true)
            IconButton({ edit(SeriesEdit.Add) }) { Icon(Icons.Rounded.Add, stringResource(R.string.series_add_episodes)) }
            Box {
                IconButton({ more = true }) { Icon(Icons.Rounded.MoreHoriz, stringResource(R.string.series_details)) }
                DropdownMenu(more, { more = false }) {
                    DropdownMenuItem({ Text(stringResource(R.string.rename)) }, { edit(SeriesEdit.Rename) })
                    DropdownMenuItem({ Text(stringResource(R.string.series_photo)) }, {
                        more = false
                        chooseCover()
                    }, leadingIcon = { Icon(Icons.Rounded.Photo, null) })
                    if (id in store.seriesArtwork) DropdownMenuItem(
                        { Text(stringResource(R.string.series_photo_reset)) },
                        { more = false; store.updateCover(id, null) },
                        leadingIcon = { Icon(Icons.Rounded.Restore, null) })
                    if (episodes.size > 1) DropdownMenuItem({ Text(stringResource(R.string.series_reorder)) },
                        { edit(SeriesEdit.Reorder) })
                    DropdownMenuItem({ Text(stringResource(R.string.move_to_folder)) }, { edit(SeriesEdit.Move) })
                    DropdownMenuItem({ Text(stringResource(R.string.series_dissolve), color = MaterialTheme.colorScheme.error) },
                        { edit(SeriesEdit.Dissolve) })
                }
            }
        }
        if (episodes.isEmpty()) {
            Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(14.dp, Alignment.CenterVertically)) {
                Text(stringResource(R.string.series_empty), color = MaterialTheme.colorScheme.onSurfaceVariant)
                Button({ edit(SeriesEdit.Add) }) { Text(stringResource(R.string.series_add_episodes)) }
            }
        } else LazyColumn(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            items(episodes, key = { it.s("id") }) { video ->
                LibraryVideoRow(store, video, { remove(video.s("id")) })
            }
        }
    }
    val dismiss = { edit(null) }
    when (editing) {
        SeriesEdit.Add -> BatchEpisodes(store, series, episodes, dismiss)
        SeriesEdit.Rename -> SeriesNameDialog(store, dismiss, editing = series)
        SeriesEdit.Reorder -> ReorderEpisodes(store, id, episodes, dismiss)
        SeriesEdit.Move -> FolderPicker(store.state.list("folders"), series.s("folder"), dismiss) { folder ->
            dismiss()
            store.change("series", "id" to id, "folder" to folder)
        }
        SeriesEdit.Dissolve -> Confirm(
            stringResource(R.string.series_dissolve_title), stringResource(R.string.series_dissolve_hint),
            stringResource(R.string.series_dissolve), dismiss,
        ) { store.change("seriesDissolve", "id" to id) }
        null -> Unit
    }
}
