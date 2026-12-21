package com.siulyn.kotolia.library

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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.shared.Group
import com.siulyn.kotolia.shared.clock

@Composable
internal fun LibraryVideoRow(store: LibraryStore, video: RowData, remove: () -> Unit) {
    val origin = remember(video) { CoverOrigin() }
    val favorite = video.optInt("favorite") == 1
    val duration = video.optLong("duration")
    val position = video.optLong("position")
    val progress = if (duration > 0) (position.toFloat() / duration).coerceIn(0f, 1f) else 0f
    val title = video.s("title")
    val info = when {
        position > 0 -> stringResource(R.string.resume_prefix) + clock(position) +
            (if (duration > 0) " / " + clock(duration) else "")
        video.s("kind") == "online_stream" -> stringResource(R.string.online_video)
        video.s("kind") == "downloaded" -> stringResource(R.string.downloaded)
        video.s("reference").isNotEmpty() -> stringResource(R.string.original_file)
        else -> stringResource(R.string.local_video)
    }
    Group {
        Row(
            Modifier.fillMaxWidth().clickable(onClickLabel = stringResource(R.string.play)) { store.openMedia(video, origin) }
                .padding(start = 12.dp, top = 12.dp, bottom = 12.dp, end = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            VideoCover(store, video, origin = origin)
            Column(Modifier.weight(1f).padding(start = 12.dp, end = 4.dp),
                verticalArrangement = Arrangement.spacedBy(5.dp)) {
                Text(title, style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.SemiBold,
                    maxLines = 2, overflow = TextOverflow.Ellipsis)
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    if (favorite) Icon(Icons.Rounded.Star, stringResource(R.string.in_favorites),
                        Modifier.size(16.dp), tint = MaterialTheme.colorScheme.primary)
                    if (video.optInt("tracks") > 0) Icon(Icons.Rounded.ClosedCaption, stringResource(R.string.subtitles),
                        Modifier.size(16.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
                    Text(stringResource(R.string.library_episode, video.optInt("episode", 1)) + " · " + info, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                if (progress > 0f) LinearProgressIndicator(
                    progress = { progress }, modifier = Modifier.fillMaxWidth().height(4.dp),
                )
            }
            VideoMenu(store, video, null, remove)
        }
    }
}

@Composable
internal fun VideoMenu(
    store: LibraryStore, video: RowData, move: (() -> Unit)? = null, remove: (() -> Unit)? = null,
    expanded: MutableState<Boolean> = remember(video.s("id")) { mutableStateOf(false) },
) {
    val favorite = video.optInt("favorite") == 1
    val title = video.s("title")
    var menu by expanded
    var renumber by remember { mutableStateOf<Boolean?>(null) }
    val id = video.s("id")
    val chooseCover = rememberCoverPicker(store, id)
    var rename by remember(id) { mutableStateOf(false) }
    if (rename) com.siulyn.kotolia.shared.RenameDialog(store, video, false) { rename = false }
    renumber?.let { AssignSeries(store, video, it) { renumber = null } }
    Box {
        IconButton({ menu = true }) {
            Icon(Icons.Rounded.MoreHoriz, stringResource(R.string.video_actions, title))
        }
        DropdownMenu(menu, { menu = false }) {
            DropdownMenuItem({ Text(stringResource(R.string.choose_cover)) }, { menu = false; chooseCover() },
                leadingIcon = { Icon(Icons.Rounded.Photo, null) })
            DropdownMenuItem({ Text(stringResource(R.string.reset_cover)) }, { menu = false; store.updateCover(id, null) },
                leadingIcon = { Icon(Icons.Rounded.Restore, null) })
            DropdownMenuItem({ Text(stringResource(R.string.rename)) }, { menu = false; rename = true },
                leadingIcon = { Icon(Icons.Rounded.Edit, null) })
            DropdownMenuItem(
                text = { Text(favoriteLabel(video)) },
                onClick = {
                    menu = false
                    store.change("favorite", "id" to video.s("id"))
                },
                leadingIcon = { Icon(if (favorite) Icons.Rounded.Star else Icons.Rounded.StarBorder, null) },
            )
            DropdownMenuItem(
                text = { Text(stringResource(if (video.isEpisode) R.string.series_transfer else R.string.series_add)) },
                onClick = { menu = false; renumber = false },
                leadingIcon = { Icon(Icons.Rounded.VideoLibrary, null) },
            )
            if (video.isEpisode) {
                DropdownMenuItem(
                    text = { Text(stringResource(R.string.series_renumber)) },
                    onClick = { menu = false; renumber = true },
                    leadingIcon = { Icon(Icons.Rounded.Edit, null) },
                )
                val cover = video.s("coverId") == id
                val photo = video.collectionId in store.seriesArtwork
                DropdownMenuItem(
                    text = { Text(stringResource(if (cover && !photo) R.string.series_cover_current else R.string.series_cover)) },
                    onClick = {
                        menu = false
                        store.launch {
                            store.request("series", "id" to video.collectionId, "coverId" to id)
                            if (photo) store.updateCover(video.collectionId, null)
                            store.reload()
                        }
                    },
                    enabled = !cover || photo,
                    leadingIcon = { Icon(Icons.Rounded.Image, null) },
                )
                DropdownMenuItem(
                    text = { Text(stringResource(R.string.series_detach)) },
                    onClick = { menu = false; store.change("seriesDetach", "id" to id) },
                    leadingIcon = { Icon(Icons.Rounded.RemoveCircleOutline, null) },
                )
            }
            if (move != null) DropdownMenuItem(
                text = { Text(stringResource(R.string.move_to_folder)) },
                leadingIcon = { Icon(Icons.AutoMirrored.Rounded.DriveFileMove, null) },
                onClick = { menu = false; move() },
            )
            if (remove != null) DropdownMenuItem(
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
    IconButton({ store.change(if (series) "seriesFavorite" else "favorite", "id" to video.s("id")) }) {
        Icon(if (saved) Icons.Rounded.Star else Icons.Rounded.StarBorder, favoriteLabel(video, series || video.isEpisode),
            modifier = if (overlay) Modifier.background(Color.Black.copy(.54f), RoundedCornerShape(20.dp))
                .padding(6.dp).size(20.dp) else Modifier,
            tint = if (saved) Color(0xFFFFBE35) else if (overlay) Color.White else LocalContentColor.current)
    }
}

@Composable
internal fun LibraryCard(
    store: LibraryStore, video: RowData, cover: RowData, resume: Boolean, count: Int,
    episodes: () -> Unit, move: () -> Unit, remove: () -> Unit,
) {
    val duration = video.optLong("duration")
    val at = video.optLong("position")
    val grouped = video.isEpisode
    val origin = remember(video) { CoverOrigin() }
    val play = { store.openMedia(video, origin) }
    val open = if (grouped) episodes else play
    val progress = if (duration > 0) (at.toFloat() / duration).coerceIn(0f, 1f) else 0f
    val detail = when {
        resume -> (if (video.isEpisode) stringResource(R.string.library_episode, video.optInt("episode", 1)) + " · " else "") + clock(at)
        count > 1 -> stringResource(R.string.library_episodes) + " · " + count
        video.isEpisode -> stringResource(R.string.library_episode, video.optInt("episode", 1))
        duration > 0 -> clock(duration)
        video.s("kind") == "online_stream" -> stringResource(R.string.online_video)
        video.s("kind") == "downloaded" -> stringResource(R.string.downloaded)
        else -> stringResource(R.string.local_video)
    }
    Column {
        Box(Modifier.fillMaxWidth().aspectRatio(16f / 9f).clip(RoundedCornerShape(14.dp))
            .clickable(onClickLabel = stringResource(if (grouped && !resume) R.string.library_episodes else R.string.play),
                onClick = if (resume) play else open)) {
            VideoCover(store, cover, Modifier.matchParentSize(), origin = origin)
            if (grouped) SeriesArtwork(store, video.collectionId, Modifier.matchParentSize())
            Box(Modifier.align(Alignment.TopEnd)) { FavoriteButton(store, video, overlay = true) }
            Row(Modifier.align(Alignment.BottomStart).padding(8.dp)
                .background(Color.Black.copy(.64f), RoundedCornerShape(6.dp)).padding(horizontal = 6.dp, vertical = 3.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                if (resume) Icon(Icons.Rounded.PlayArrow, null, Modifier.size(16.dp), tint = Color.White)
                if (video.optInt("tracks") > 0) Icon(Icons.Rounded.ClosedCaption, stringResource(R.string.subtitles),
                    Modifier.size(16.dp), tint = Color.White)
                Text(detail, color = Color.White, style = MaterialTheme.typography.labelSmall, maxLines = 1)
            }
            if (progress > 0f) LinearProgressIndicator(progress = { progress },
                modifier = Modifier.fillMaxWidth().height(4.dp).align(Alignment.BottomCenter))
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(video.displayTitle, modifier = Modifier.weight(1f).clickable(onClick = open).padding(vertical = 8.dp),
                style = MaterialTheme.typography.titleSmall, maxLines = 2, overflow = TextOverflow.Ellipsis)
            if (grouped) IconButton(onClick = episodes) {
                Icon(Icons.AutoMirrored.Rounded.PlaylistPlay, stringResource(R.string.library_episodes))
            } else VideoMenu(store, video, move, remove)
        }
    }
}
