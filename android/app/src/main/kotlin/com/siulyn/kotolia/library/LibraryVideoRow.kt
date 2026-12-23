package com.siulyn.kotolia.library

import com.siulyn.kotolia.core.CoreCommand
import com.siulyn.kotolia.core.MediaRecord
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.DriveFileMove
import androidx.compose.material.icons.automirrored.rounded.PlaylistPlay
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.shared.clock
import com.siulyn.kotolia.shared.PopMenu
import com.siulyn.kotolia.shared.PopMenuItem
import com.siulyn.kotolia.shared.SoftProgress

@Composable
internal fun LibraryVideoRow(store: LibraryStore, video: RowData, remove: () -> Unit) {
    val origin = remember(video) { CoverOrigin() }
    val favorite = video.optInt("favorite") == 1
    val duration = video.optLong("duration")
    val position = video.optLong("position")
    val progress = if (duration > 0) (position.toFloat() / duration).coerceIn(0f, 1f) else 0f
    val title = video.s("title").withoutVideoExtension()
    val time = when {
        progress > 0f && progress < 1f -> stringResource(R.string.stage_left, clock(duration - position))
        duration > 0 -> clock(duration)
        else -> null
    }
    Row(
        Modifier.fillMaxWidth().clickable(onClickLabel = stringResource(R.string.play)) { store.openMedia(video, origin) }
            .padding(start = 20.dp, top = 8.dp, bottom = 8.dp, end = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box {
            VideoCover(store, video, Modifier.size(128.dp, 80.dp), origin = origin)
            if (progress > 0f) WatchedBar(progress, Modifier.width(128.dp).align(Alignment.BottomStart).padding(7.dp))
        }
        Column(Modifier.weight(1f).padding(start = 14.dp, end = 4.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(title, style = MaterialTheme.typography.titleMedium, maxLines = 2, overflow = TextOverflow.Ellipsis)
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                val soft = MaterialTheme.colorScheme.onSurfaceVariant
                Text(stringResource(R.string.library_episode, video.optInt("episode", 1)), style = MaterialTheme.typography.bodySmall, color = soft)
                if (time != null) Text(time, style = MaterialTheme.typography.bodySmall, color = soft)
                if (MediaRecord(video).hasSubtitleVersions) Icon(Icons.Rounded.ClosedCaption, stringResource(R.string.subtitles), Modifier.size(15.dp), tint = soft)
                if (favorite) Icon(Icons.Rounded.Star, stringResource(R.string.in_favorites), Modifier.size(15.dp), tint = Color(0xFFE8A317))
            }
            if (!video.onDevice || video.s("kind") == "downloaded") SourceLabel(store, video, MaterialTheme.colorScheme.onSurfaceVariant)
        }
        VideoMenu(store, video, null, remove)
    }
}

@Composable
internal fun VideoMenu(
    store: LibraryStore, video: RowData, move: (() -> Unit)? = null, remove: (() -> Unit)? = null,
    expanded: MutableState<Boolean> = remember(video.s("id")) { mutableStateOf(false) },
    button: Boolean = true,
) {
    val favorite = video.optInt("favorite") == 1
    val title = video.s("title").withoutVideoExtension()
    var menu by expanded
    var renumber by remember { mutableStateOf<Boolean?>(null) }
    val id = video.s("id")
    val chooseCover = rememberCoverPicker(store, id)
    var rename by remember(id) { mutableStateOf(false) }
    if (rename) com.siulyn.kotolia.shared.RenameDialog(store, video, false) { rename = false }
    renumber?.let { AssignSeries(store, video, it) { renumber = null } }
    Box(if (button) Modifier else Modifier.fillMaxSize()) {
        if (button) IconButton({ menu = true }) {
            Icon(Icons.Rounded.MoreHoriz, stringResource(R.string.video_actions, title))
        }
        PopMenu(menu, { menu = false }) {
            PopMenuItem({ Text(stringResource(R.string.choose_cover)) }, { menu = false; chooseCover() },
                leadingIcon = { Icon(Icons.Rounded.Photo, null) })
            PopMenuItem({ Text(stringResource(R.string.reset_cover)) }, { menu = false; store.updateCover(id, null) },
                leadingIcon = { Icon(Icons.Rounded.Restore, null) })
            PopMenuItem({ Text(stringResource(R.string.rename)) }, { menu = false; rename = true },
                leadingIcon = { Icon(Icons.Rounded.Edit, null) })
            PopMenuItem(
                text = { Text(favoriteLabel(video)) },
                onClick = {
                    menu = false
                    store.change(CoreCommand.toggleFavorite(video.s("id")))
                },
                leadingIcon = { Icon(if (favorite) Icons.Rounded.Star else Icons.Rounded.StarBorder, null) },
            )
            PopMenuItem(
                text = { Text(stringResource(if (video.isEpisode) R.string.series_transfer else R.string.series_add)) },
                onClick = { menu = false; renumber = false },
                leadingIcon = { Icon(Icons.Rounded.VideoLibrary, null) },
            )
            if (video.isEpisode) {
                PopMenuItem(
                    text = { Text(stringResource(R.string.series_renumber)) },
                    onClick = { menu = false; renumber = true },
                    leadingIcon = { Icon(Icons.Rounded.Edit, null) },
                )
                val cover = video.s("coverId") == id
                val photo = video.collectionId in store.seriesArtwork
                PopMenuItem(
                    text = { Text(stringResource(if (cover && !photo) R.string.series_cover_current else R.string.series_cover)) },
                    onClick = {
                        menu = false
                        store.launch {
                            store.request(CoreCommand.Series.cover(video.collectionId, id))
                            if (photo) store.updateCover(video.collectionId, null)
                            store.reload()
                        }
                    },
                    enabled = !cover || photo,
                    leadingIcon = { Icon(Icons.Rounded.Image, null) },
                )
                PopMenuItem(
                    text = { Text(stringResource(R.string.series_detach)) },
                    onClick = { menu = false; store.change(CoreCommand.Series.detach(id)) },
                    leadingIcon = { Icon(Icons.Rounded.RemoveCircleOutline, null) },
                )
            }
            if (move != null) PopMenuItem(
                text = { Text(stringResource(R.string.move_to_folder)) },
                leadingIcon = { Icon(Icons.AutoMirrored.Rounded.DriveFileMove, null) },
                onClick = { menu = false; move() },
            )
            if (remove != null) PopMenuItem(
                text = { Text(stringResource(R.string.remove), color = MaterialTheme.colorScheme.error) },
                leadingIcon = { Icon(Icons.Rounded.DeleteOutline, null, tint = MaterialTheme.colorScheme.error) },
                onClick = { menu = false; remove() },
            )
        }
    }
}

@Composable
private fun favoriteLabel(video: RowData, series: Boolean = video.isEpisode): String {
    val saved = video.optInt("favorite") == 1
    return stringResource(when {
        series && saved -> R.string.library_unstar_series
        series -> R.string.library_star_series
        saved -> R.string.remove_from_favorites
        else -> R.string.add_to_favorites
    })
}

@Composable
internal fun FavoriteButton(store: LibraryStore, video: RowData, overlay: Boolean = false, series: Boolean = false) {
    val saved = video.optInt("favorite") == 1
    val id = video.s("id")
    IconButton({ store.change(if (series) CoreCommand.Series.toggleFavorite(id) else CoreCommand.toggleFavorite(id)) }) {
        Icon(if (saved) Icons.Rounded.Star else Icons.Rounded.StarBorder, favoriteLabel(video, series || video.isEpisode),
            modifier = if (overlay) Modifier.background(Color.Black.copy(.54f), RoundedCornerShape(20.dp))
                .padding(6.dp).size(20.dp) else Modifier,
            tint = if (saved) Color(0xFFFFBE35) else if (overlay) Color.White else LocalContentColor.current)
    }
}
