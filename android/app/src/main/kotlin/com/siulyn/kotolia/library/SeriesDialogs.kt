package com.siulyn.kotolia.library

import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.CoreCommand
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.shared.FullDialog
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.shared.SoftAlert
import com.siulyn.kotolia.shared.SoftCheck
import com.siulyn.kotolia.shared.SoftField

@Composable
private fun EpisodeField(number: String, batch: Boolean, conflict: Boolean, count: Int = 1, update: (String) -> Unit) {
    val invalid = number.isNotBlank() && (number.toIntOrNull() ?: 0) !in 1..(10000 - count.coerceAtLeast(1))
    SoftField(
        value = number, onValueChange = { if (it.length <= 4 && it.all { c -> c in '0'..'9' }) update(it) },
        modifier = Modifier.fillMaxWidth(), singleLine = true,
        label = { Text(stringResource(if (batch) R.string.series_start else R.string.series_number)) },
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
        isError = conflict || invalid,
    )
    if (conflict || invalid) Text(stringResource(if (invalid) R.string.core_invalid_episode else R.string.series_conflict),
        color = MaterialTheme.colorScheme.error,
        style = MaterialTheme.typography.bodySmall)
}

/** Creating the series together with its first episode is a single core operation. */
@Composable
internal fun SeriesNameDialog(
    store: LibraryStore, close: () -> Unit, editing: RowData? = null,
    first: RowData? = null, folder: String = "", created: (String) -> Unit = {},
) {
    var name by rememberSaveable { mutableStateOf(editing?.s("title").orEmpty()) }
    var number by rememberSaveable { mutableStateOf("1") }
    val existing = remember(store.state) { store.state.series.map { it.row } }
    val duplicate = existing.any { it.s("id") != editing?.s("id") && it.s("title").equals(name.trim(), true) }
    SoftAlert(
        onDismissRequest = close,
        title = { Text(stringResource(if (editing == null) R.string.series_new else R.string.rename)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                SoftField(name, { if (it.toByteArray().size <= 180 || it.length < name.length) name = it },
                    singleLine = true, isError = duplicate, label = { Text(stringResource(R.string.series_name)) })
                if (duplicate) Text(stringResource(R.string.core_series_name_conflict), color = MaterialTheme.colorScheme.error,
                    style = MaterialTheme.typography.bodySmall)
                if (first != null) EpisodeField(number, false, false) { number = it }
            }
        },
        confirmButton = {
            TextButton({
                close()
                if (editing != null) store.change(CoreCommand.Series.rename(editing.s("id"), name.trim()))
                else store.newSeries(name.trim(), folder, first?.s("id"), number.toInt(), created)
            }, enabled = !duplicate && name.isNotBlank() && name.trim().toByteArray().size <= 180 &&
                (number.toIntOrNull() ?: 0) > 0) { Text(stringResource(R.string.save)) }
        },
        dismissButton = { TextButton(close) { Text(stringResource(R.string.cancel)) } },
    )
}

@Composable
internal fun AssignSeries(store: LibraryStore, video: RowData, renumber: Boolean, close: () -> Unit) {
    val series = remember(store.state) { store.state.series.map { it.row } }
    val destinations = series.filterNot { it.s("id") == video.collectionId }
    var target by rememberSaveable { mutableStateOf(if (renumber) video.collectionId else null) }
    val destination = series.find { it.s("id") == target }
    when {
        target == "" || (!renumber && destinations.isEmpty()) ->
            SeriesNameDialog(store, close, first = video, folder = video.s("folder"))
        destination != null -> {
            val id = destination.s("id")
            val episodes = remember(store.state, id) { episodesFor(store.media, id) }
            var number by rememberSaveable(id) {
                mutableStateOf(if (renumber) video.optInt("episode").toString() else nextNumber(episodes))
            }
            val available = availableNumbers(episodes, number, 1, video.s("id"))
            SoftAlert(
                onDismissRequest = close,
                title = { Text(stringResource(if (renumber) R.string.series_renumber else R.string.series_add)) },
                text = {
                    Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(destination.s("title"), style = MaterialTheme.typography.titleMedium)
                        Text(video.s("title"), maxLines = 2, overflow = TextOverflow.Ellipsis)
                        EpisodeField(number, false, !available && (number.toIntOrNull() ?: 0) > 0) { number = it }
                    }
                },
                confirmButton = {
                    TextButton({
                        close()
                        store.addEpisodes(id, listOf(video.s("id")), number.toInt())
                    }, enabled = available && (!renumber || video.optInt("episode") != number.toIntOrNull())) {
                        Text(stringResource(R.string.save))
                    }
                },
                dismissButton = { TextButton(close) { Text(stringResource(R.string.cancel)) } },
            )
        }
        else -> SoftAlert(
            onDismissRequest = close,
            title = { Text(stringResource(if (video.isEpisode) R.string.series_transfer else R.string.series_add)) },
            text = {
                LazyColumn {
                    item {
                        TextButton({ target = "" }) {
                            Icon(Icons.Rounded.Add, null)
                            Text(stringResource(R.string.series_new))
                        }
                    }
                    items(destinations, key = { it.s("id") }) { item ->
                        Row(Modifier.fillMaxWidth().clickable { target = item.s("id") }.heightIn(min = 52.dp),
                            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                            Icon(Icons.Rounded.VideoLibrary, null, tint = MaterialTheme.colorScheme.primary)
                            Text(item.s("title"), Modifier.weight(1f))
                            Icon(Icons.Rounded.ChevronRight, null)
                        }
                    }
                }
            },
            confirmButton = { TextButton(close) { Text(stringResource(R.string.cancel)) } },
        )
    }
}

@Composable
internal fun SeriesEditor(
    title: String, valid: Boolean, close: () -> Unit, save: () -> Unit,
    content: @Composable ColumnScope.() -> Unit,
) {
    FullDialog(close) {
        Surface(Modifier.widthIn(max = 620.dp).fillMaxSize(), color = MaterialTheme.colorScheme.background) {
            Column(Modifier.safeDrawingPadding().padding(horizontal = 16.dp)) {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    TextButton(close) { Text(stringResource(R.string.cancel)) }
                    Text(title, Modifier.weight(1f), style = MaterialTheme.typography.titleMedium, maxLines = 1,
                        overflow = TextOverflow.Ellipsis)
                    TextButton(save, enabled = valid) { Text(stringResource(R.string.save)) }
                }
                content()
            }
        }
    }
}

@Composable
internal fun BatchEpisodes(store: LibraryStore, series: RowData, episodes: List<RowData>, close: () -> Unit) {
    val id = series.s("id")
    val candidates = remember(store.state, id) { store.media.filter { it.collectionId != id } }
    var selected by rememberSaveable { mutableStateOf(listOf<String>()) }
    var number by rememberSaveable { mutableStateOf(nextNumber(episodes)) }
    val available = availableNumbers(episodes, number, selected.size)
    SeriesEditor(stringResource(R.string.series_add_episodes), available, close, {
        close()
        store.addEpisodes(id, selected, number.toInt())
    }) {
        LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(vertical = 8.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)) {
            item {
                Text(stringResource(if (candidates.isEmpty()) R.string.series_no_candidates else R.string.series_select_hint),
                    style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                if (candidates.isNotEmpty()) EpisodeField(number, true,
                    selected.isNotEmpty() && !available && (number.toIntOrNull() ?: 0) > 0, selected.size) { number = it }
            }
            items(candidates, key = { it.s("id") }) { video ->
                val key = video.s("id")
                val index = selected.indexOf(key)
                fun toggle() { selected = if (index < 0) selected + key else selected - key }
                Row(Modifier.fillMaxWidth().clickable { toggle() }.padding(vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    VideoCover(store, video, Modifier.size(76.dp, 48.dp))
                    Column(Modifier.weight(1f)) {
                        Text(video.s("title"), maxLines = 2, overflow = TextOverflow.Ellipsis)
                        if (video.isEpisode) Text(video.displayTitle, style = MaterialTheme.typography.bodySmall)
                        if (index >= 0 && available) Text(stringResource(R.string.library_episode, number.toInt() + index),
                            style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.primary)
                    }
                    SoftCheck(index >= 0, onCheckedChange = null)
                }
            }
        }
    }
}
