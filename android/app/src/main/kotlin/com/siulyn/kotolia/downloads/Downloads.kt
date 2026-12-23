package com.siulyn.kotolia.downloads

import com.siulyn.kotolia.core.CoreCommand
import com.siulyn.kotolia.core.DownloadRecord
import com.siulyn.kotolia.core.MediaRecord
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.lazy.grid.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.library.AssignSeries
import com.siulyn.kotolia.library.CoverOrigin
import com.siulyn.kotolia.library.VideoCover
import com.siulyn.kotolia.library.WatchedBar
import com.siulyn.kotolia.library.displayTitle
import com.siulyn.kotolia.library.isEpisode
import com.siulyn.kotolia.library.openMedia
import com.siulyn.kotolia.library.removeMedia
import com.siulyn.kotolia.shared.Confirm
import com.siulyn.kotolia.shared.EmptyState
import com.siulyn.kotolia.shared.dayLabel
import com.siulyn.kotolia.shared.localDay
import com.siulyn.kotolia.shared.pressScale
import com.siulyn.kotolia.shared.sizeText
import java.io.File
import java.util.UUID
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject
import com.siulyn.kotolia.shared.PopMenu
import com.siulyn.kotolia.shared.PopMenuItem
import com.siulyn.kotolia.shared.SoftProgress

private fun amount(bytes: Long) = when {
    bytes >= 1_000_000 -> sizeText(bytes)
    bytes >= 1000 -> "%.1f KB".format(bytes / 1000.0)
    else -> "$bytes B"
}

/** A transfer sits at the time it began, a saved film at the time it finished. */
private sealed class DownloadEntry(val id: String, val time: Long) {
    class Transfer(val task: DownloadRecord) : DownloadEntry(task.id, task.createdAt)
    class Saved(val video: MediaRecord) : DownloadEntry(video.id, video.downloadedAt)
}

/** Everything downloaded or on its way, newest first, under the day it belongs to. */
@Composable
internal fun Downloads(store: LibraryStore) {
    val tasks = store.state.downloads
    val media = store.media
    val finished = remember(media) { media.map(::MediaRecord).filter { it.downloaded } }
    val days = remember(tasks, finished) {
        (tasks.map { DownloadEntry.Transfer(it) } + finished.map { DownloadEntry.Saved(it) })
            .sortedByDescending { it.time }.groupBy { localDay(it.time) }
    }
    val space by produceState<SavedSize?>(null, finished) {
        value = withContext(Dispatchers.IO) {
            SavedSize(finished.associate { it.id to File(store.root, it.path).length() }, store.root.usableSpace)
        }
    }
    var removing by remember { mutableStateOf<RowData?>(null) }
    LazyVerticalGrid(GridCells.Adaptive(300.dp), Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 18.dp, vertical = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        val whole: LazyGridItemSpanScope.() -> GridItemSpan = { GridItemSpan(maxLineSpan) }
        if (days.isEmpty()) item(span = whole) {
            EmptyState(Icons.Rounded.DownloadForOffline, stringResource(R.string.no_downloads_yet), stringResource(R.string.no_downloads))
        }
        if (finished.isNotEmpty()) item("space", span = whole) { SavedSpace(space) }
        days.forEach { (day, entries) ->
            item("day-$day", span = whole) {
                Text(dayLabel(entries.first().time), Modifier.animateItem().padding(top = 12.dp).semantics { heading() },
                    style = MaterialTheme.typography.titleLarge)
            }
            items(entries, key = { it.id }) { entry ->
                when (entry) {
                    is DownloadEntry.Transfer -> DownloadRow(store, entry.task, Modifier.animateItem())
                    is DownloadEntry.Saved -> SavedFilm(store, entry.video, space?.files?.get(entry.id) ?: 0, Modifier.animateItem()) {
                        removing = entry.video.row
                    }
                }
            }
        }
    }
    removing?.let { video ->
        Confirm(stringResource(R.string.confirm_remove_video), video.s("title") + "\n\n" + stringResource(R.string.remove_copy_detail),
            stringResource(R.string.remove), { removing = null }) { store.removeMedia(video) }
    }
}

private class SavedSize(val files: Map<String, Long>, val free: Long) {
    val used = files.values.sum()
}

/** How much the saved films take up beside what is still free. */
@Composable
private fun SavedSpace(space: SavedSize?) {
    val colors = MaterialTheme.colorScheme
    Surface(Modifier.fillMaxWidth(), shape = CircleShape) {
        Row(Modifier.heightIn(min = 48.dp).padding(horizontal = 16.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            Icon(Icons.Rounded.Storage, null, Modifier.size(19.dp), tint = colors.primary)
            Text(space?.let { sizeText(it.used) } ?: " ", style = MaterialTheme.typography.labelLarge)
            SoftProgress({ space?.let { (it.used.toFloat() / (it.used + it.free).coerceAtLeast(1)).coerceAtLeast(.02f) } ?: 0f },
                Modifier.weight(1f).height(5.dp))
            space?.let { Text(stringResource(R.string.space_free, sizeText(it.free)), color = colors.onSurfaceVariant,
                style = MaterialTheme.typography.bodySmall) }
        }
    }
}

@Composable
private fun SavedFilm(store: LibraryStore, video: MediaRecord, size: Long, modifier: Modifier, remove: () -> Unit) {
    val press = remember { MutableInteractionSource() }
    val origin = remember(video.id) { CoverOrigin() }
    val length = video.duration
    val watched = if (length > 0) (video.position.toFloat() / length).coerceIn(0f, 1f) else 0f
    Surface(modifier.fillMaxWidth().pressScale(press), shape = MaterialTheme.shapes.large) {
        Row(Modifier.clickable(press, null, onClickLabel = stringResource(R.string.play)) { store.openMedia(video.row, origin) }
            .padding(start = 10.dp, top = 10.dp, bottom = 10.dp, end = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(112.dp, 70.dp)) {
                VideoCover(store, video.row, Modifier.matchParentSize(), origin = origin)
                if (watched > 0f) WatchedBar(watched, Modifier.align(Alignment.BottomCenter).padding(7.dp))
            }
            Column(Modifier.weight(1f).padding(start = 14.dp, end = 4.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(video.row.displayTitle, maxLines = 2, overflow = TextOverflow.Ellipsis,
                    style = MaterialTheme.typography.titleSmall)
                val detail = listOfNotNull(
                    if (video.row.isEpisode) stringResource(R.string.library_episode, video.episode) else null,
                    sizeText(size).takeIf { size > 0 }).joinToString(" · ")
                if (detail.isNotEmpty()) Text(detail, maxLines = 1, overflow = TextOverflow.Ellipsis,
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            SavedFilmMenu(store, video.row, remove)
        }
    }
}

/** Only what belongs to a download. The library has the full set of video actions. */
@Composable
private fun SavedFilmMenu(store: LibraryStore, video: RowData, remove: () -> Unit) {
    var menu by remember { mutableStateOf(false) }
    var assigning by remember { mutableStateOf(false) }
    if (assigning) AssignSeries(store, video, video.isEpisode) { assigning = false }
    Box {
        IconButton({ menu = true }) { Icon(Icons.Rounded.MoreHoriz, stringResource(R.string.video_actions, video.displayTitle)) }
        PopMenu(menu, { menu = false }) {
            PopMenuItem({ Text(stringResource(if (video.isEpisode) R.string.series_renumber else R.string.series_add)) },
                { menu = false; assigning = true },
                leadingIcon = { Icon(if (video.isEpisode) Icons.Rounded.Edit else Icons.Rounded.VideoLibrary, null) })
            PopMenuItem({ Text(stringResource(R.string.remove), color = MaterialTheme.colorScheme.error) },
                { menu = false; remove() },
                leadingIcon = { Icon(Icons.Rounded.DeleteOutline, null, tint = MaterialTheme.colorScheme.error) })
        }
    }
}

@Composable
private fun DownloadRow(store: LibraryStore, task: DownloadRecord, modifier: Modifier) {
    val key = task.id
    val active = store.transfers.find { it.key == key }
    val bytes = active?.bytes ?: task.bytes
    val total = active?.total ?: task.total
    val done = active?.segments ?: task.segments
    val count = active?.count ?: task.count
    val percent = when {
        count > 0 -> done * 100 / count
        total > 0 -> (bytes * 100 / total).toInt().coerceIn(0, 100)
        else -> null
    }
    val failed = active == null && task.failed
    val status = when {
        active?.queued == true -> stringResource(R.string.download_queued)
        active?.finalizing == true -> stringResource(R.string.saving)
        active != null -> stringResource(R.string.download_speed_prefix) + amount(active.speed) + "/s"
        failed -> stringResource(R.string.download_failed)
        else -> stringResource(R.string.paused)
    }
    var removing by remember { mutableStateOf(false) }
    val playable = if (active == null) store.canDownload else !active.queued && !active.finalizing && !active.plainTransfer
    val detail = when {
        total > 0 -> amount(bytes) + " / " + amount(total)
        count > 0 -> androidx.compose.ui.res.pluralStringResource(R.plurals.segment_count, count, done, count)
        bytes > 0 -> amount(bytes)
        else -> ""
    }
    val colors = MaterialTheme.colorScheme
    // The title being saved lends its artwork to the download.
    val film = remember(store.state, task) {
        JSONObject((store.playableMedia.find { it.s("url").isNotEmpty() && it.s("url") == task.url } ?: JSONObject().put("id", key)).toString())
            .apply { if (task.title.isNotEmpty()) put("title", task.title) }
    }
    Surface(modifier.fillMaxWidth(), shape = MaterialTheme.shapes.large) {
        Row(Modifier.padding(start = 10.dp, top = 10.dp, bottom = 10.dp, end = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(112.dp, 70.dp).clip(RoundedCornerShape(14.dp))
                .clickable(playable, stringResource(R.string.play)) {
                    store.downloadVideo(task.url, task.title, key = key, play = true)
                }.testTag("downloads.play"), contentAlignment = Alignment.Center) {
                VideoCover(store, film, Modifier.matchParentSize())
                if (playable) Box(Modifier.size(32.dp).background(Color.Black.copy(.5f), CircleShape), contentAlignment = Alignment.Center) {
                    Icon(Icons.Rounded.PlayArrow, stringResource(R.string.play), Modifier.size(20.dp), tint = Color.White)
                }
            }
            Column(Modifier.weight(1f).padding(start = 14.dp, end = 4.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(film.displayTitle, maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.titleSmall)
                Text(status, maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodySmall,
                    color = if (failed) colors.error else colors.onSurfaceVariant)
                SoftProgress({ (percent ?: 0) / 100f }, Modifier.fillMaxWidth().padding(top = 2.dp).height(5.dp),
                    if (failed) colors.error else colors.primary)
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    if (percent != null) Text("$percent%", style = MaterialTheme.typography.labelSmall, fontWeight = FontWeight.Bold)
                    Text(detail, maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.labelSmall,
                        color = colors.onSurfaceVariant)
                }
            }
            if (active == null) {
                var options by remember { mutableStateOf(false) }
                Box {
                    IconButton({ options = true }, Modifier.width(40.dp)) { Icon(Icons.Rounded.MoreHoriz, stringResource(R.string.download_options)) }
                    PopMenu(options, { options = false }) {
                        PopMenuItem({ Text(stringResource(R.string.remove_download), color = colors.error) },
                            { options = false; removing = true })
                    }
                }
                FilledTonalIconButton({ store.downloadVideo(task.url, task.title, key = key) }) {
                    Icon(if (failed) Icons.Rounded.Refresh else Icons.Rounded.ArrowDownward,
                        stringResource(if (failed) R.string.cloud_retry else R.string.resume))
                }
            } else if (!active.finalizing) FilledTonalIconButton({ active.worker?.cancel() }) {
                Icon(Icons.Rounded.Pause, stringResource(R.string.pause))
            }
        }
    }
    if (removing) Confirm(stringResource(R.string.confirm_remove_download), stringResource(R.string.clear_cached_data), stringResource(R.string.remove), { removing = false }) {
        if (runCatching { UUID.fromString(key).toString() }.getOrNull() == key && store.transfers.none { it.key == key }) {
            File(store.root, "incoming").listFiles()?.filter { it.name == key || it.name.startsWith("$key.") }
                ?.forEach { it.deleteRecursively() }
            store.change(CoreCommand.cancelDownload(key, task.url))
        }
    }
}
