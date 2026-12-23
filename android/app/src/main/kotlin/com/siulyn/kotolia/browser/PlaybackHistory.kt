package com.siulyn.kotolia.browser

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.library.openMedia
import com.siulyn.kotolia.shared.Confirm
import com.siulyn.kotolia.shared.clock
import com.siulyn.kotolia.shared.PopMenu
import com.siulyn.kotolia.shared.PopMenuItem

@Composable
internal fun PlaybackHistory(store: LibraryStore, close: () -> Unit) {
    val rows = remember(store.state) { store.playbackHistory }
    var clear by remember { mutableStateOf(false) }
    var duration by remember { mutableStateOf(false) }
    val periods = mapOf(0 to R.string.keep_all, 7 to R.string.keep_week, 30 to R.string.keep_month)
    BackHandler { close() }
    Column(Modifier.widthIn(max = 740.dp).fillMaxSize().padding(horizontal = 16.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            IconButton(close) { Icon(Icons.AutoMirrored.Rounded.ArrowBack, stringResource(R.string.back)) }
            Text(stringResource(R.string.play_history), Modifier.weight(1f), style = MaterialTheme.typography.titleLarge)
            IconButton({ clear = true }, enabled = rows.isNotEmpty()) {
                Icon(Icons.Rounded.DeleteOutline, stringResource(R.string.clear_history))
            }
        }
        Box {
            ListItem(headlineContent = { Text(stringResource(R.string.keep_history)) },
                supportingContent = { Text(stringResource(periods[store.state.optInt("historyDays")] ?: R.string.keep_all)) },
                modifier = Modifier.clickable { duration = true })
            PopMenu(duration, { duration = false }) {
                periods.forEach { (days, title) ->
                    PopMenuItem({ Text(stringResource(title)) }, {
                        duration = false
                        store.change("historyPolicy", "days" to days)
                    })
                }
            }
        }
        LazyColumn {
            if (rows.isEmpty()) item { Text(stringResource(R.string.no_plays), Modifier.padding(16.dp)) }
            items(rows, key = { it.s("id") }) { row ->
                val id = row.s("id")
                var menu by remember { mutableStateOf(false) }
                ListItem(
                    headlineContent = { Text(row.s("title"), maxLines = 2, overflow = TextOverflow.Ellipsis) },
                    supportingContent = { Text(clock(row.optLong("position")) + " / " + clock(row.optLong("duration"))) },
                    modifier = Modifier.clickable { store.openMedia(row) },
                    trailingContent = {
                        Box {
                            IconButton({ menu = true }) { Icon(Icons.Rounded.MoreHoriz, stringResource(R.string.more)) }
                            PopMenu(menu, { menu = false }) {
                                if (row.optInt("hidden") == 1) PopMenuItem({ Text(stringResource(R.string.save_media)) }, {
                                    menu = false
                                    store.change("saveMedia", "id" to id)
                                })
                                PopMenuItem({ Text(stringResource(R.string.forget_play)) }, {
                                    menu = false
                                    store.change("forgetPlayback", "id" to id)
                                })
                            }
                        }
                    })
            }
        }
    }
    if (clear) Confirm(stringResource(R.string.clear_plays), stringResource(R.string.keep_captions),
        stringResource(R.string.clear), { clear = false }) { store.change("clearPlayback") }
}
