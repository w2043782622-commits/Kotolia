package com.siulyn.kotolia.library

import com.siulyn.kotolia.core.Settings
import com.siulyn.kotolia.core.get
import com.siulyn.kotolia.core.set
import com.siulyn.kotolia.core.remove
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.content.edit
import com.siulyn.kotolia.R
import com.siulyn.kotolia.shared.FullDialog
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.shared.clock
import org.json.JSONArray

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun LibrarySearch(store: LibraryStore, media: List<RowData>, servers: List<MediaServer>, close: () -> Unit,
                           visit: (MediaServer, RowData) -> Unit) {
    var query by rememberSaveable { mutableStateOf("") }
    var recent by remember {
        mutableStateOf(runCatching {
            val values = JSONArray(store.prefs[Settings.recentQueries])
            List(values.length()) { values.getString(it) }
        }.getOrDefault(emptyList()))
    }
    fun update(values: List<String>) {
        recent = values
        store.prefs.edit {
            if (values.isEmpty()) remove(Settings.recentQueries) else this[Settings.recentQueries] = JSONArray(values).toString()
        }
    }
    fun commit() {
        if (query.isNotBlank()) update(recent.recordQuery(query))
    }
    FullDialog(close) {
        val focus = remember { FocusRequester() }
        val manager = LocalFocusManager.current
        BoxWithConstraints(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
            val wide = maxWidth >= 600.dp && maxHeight >= 480.dp
            if (wide) Box(Modifier.matchParentSize().clickable(onClick = close))
            val panel = if (wide) Modifier.safeDrawingPadding().padding(28.dp)
                .sizeIn(maxWidth = 640.dp, maxHeight = 700.dp) else Modifier
            Surface(panel.fillMaxSize().testTag("library.search"),
                shape = if (wide) RoundedCornerShape(28.dp) else RectangleShape,
                color = MaterialTheme.colorScheme.background) {
                Column(if (wide) Modifier else Modifier.safeDrawingPadding()) {
                    Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 4.dp, top = 8.dp, bottom = 8.dp),
                        verticalAlignment = Alignment.CenterVertically) {
                        SearchBarDefaults.InputField(
                            query = query, onQueryChange = { query = it },
                            onSearch = { commit(); manager.clearFocus() },
                            expanded = true, onExpandedChange = {},
                            modifier = Modifier.weight(1f).focusRequester(focus).testTag("library.query")
                                .background(MaterialTheme.colorScheme.surface, SearchBarDefaults.inputFieldShape),
                            placeholder = { Text(stringResource(R.string.search_videos), maxLines = 1) },
                            leadingIcon = { Icon(Icons.Rounded.Search, null) },
                            trailingIcon = {
                                if (query.isNotEmpty()) IconButton({ query = ""; focus.requestFocus() }) {
                                    Icon(Icons.Rounded.Close, stringResource(R.string.clear_search))
                                }
                            },
                        )
                        TextButton(close) { Text(stringResource(R.string.cancel)) }
                    }
                    LaunchedEffect(Unit) { focus.requestFocus() }
                    val term = query.trim()
                    val found = rememberServerSearch(remember(servers.map { it.id }) { servers }, term)
                    if (term.isEmpty()) {
                        RecentQueries(recent, servers.isNotEmpty(), { query = it; focus.requestFocus() }, { update(emptyList()) })
                    } else {
                        val results = remember(media, term) { LibraryContents(media, "all", term) }
                        SearchResults(store, results, found, { from, item ->
                            commit()
                            close()
                            visit(from, item)
                        }) { item ->
                            commit()
                            close()
                            store.openMedia(item)
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun RecentQueries(recent: List<String>, servers: Boolean, select: (String) -> Unit, clear: () -> Unit) {
    if (recent.isEmpty()) {
        Text(stringResource(if (servers) R.string.search_everywhere_hint else R.string.library_search_hint), Modifier.padding(20.dp),
            style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        return
    }
    LazyColumn(contentPadding = PaddingValues(horizontal = 16.dp)) {
        item {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(stringResource(R.string.library_recent_searches), Modifier.weight(1f).semantics { heading() },
                    style = MaterialTheme.typography.titleMedium)
                TextButton(clear) { Text(stringResource(R.string.clear)) }
            }
        }
        items(recent, key = { it }) { value ->
            Row(Modifier.fillMaxWidth().clickable { select(value) }.heightIn(min = 52.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Icon(Icons.Rounded.History, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
                Text(value, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
    }
}

@Composable
private fun SearchResults(store: LibraryStore, results: LibraryContents, found: List<ServerMatches>,
                          visit: (MediaServer, RowData) -> Unit, play: (RowData) -> Unit) {
    LazyColumn(contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp)) {
        if (found.isNotEmpty()) item("device") { SearchHeading(stringResource(R.string.source_device), Icons.Rounded.PhoneAndroid) }
        if (results.isEmpty) item("none") {
            Text(stringResource(R.string.no_matching_videos), Modifier.padding(vertical = 8.dp),
                color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        results.episodes.forEach { (id, episodes) ->
            if (episodes.size > 1) item("group-$id") {
                Text(episodes.first().displayTitle, Modifier.padding(vertical = 12.dp).semantics { heading() },
                    style = MaterialTheme.typography.titleMedium, maxLines = 2, overflow = TextOverflow.Ellipsis)
            }
            items(episodes, key = { it.s("id") }) { video ->
                Row(Modifier.fillMaxWidth().clickable(onClickLabel = stringResource(R.string.play)) { play(video) }
                    .padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    VideoCover(store, video)
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text(video.s("title").withoutVideoExtension(), maxLines = 2, overflow = TextOverflow.Ellipsis,
                            style = MaterialTheme.typography.titleSmall)
                        val info = listOfNotNull(
                            if (video.isEpisode) stringResource(R.string.library_episode, video.optInt("episode")) else null,
                            video.optLong("duration").takeIf { it > 0 }?.let(::clock),
                        )
                        if (info.isNotEmpty()) Text(info.joinToString(" · "), style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    Icon(Icons.Rounded.PlayCircleOutline, null, tint = MaterialTheme.colorScheme.primary)
                }
            }
        }
        found.forEach { matches -> serverResults(store, matches) { visit(matches.server, it) } }
    }
}
