package com.siulyn.kotolia.browser

import android.net.Uri
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.shared.FullDialog
import com.siulyn.kotolia.shared.SoftField

/** Bookmarks and visited pages stay on the device and are matched there. */
@Composable
internal fun rememberSuggestions(store: LibraryStore, query: String, limit: Int = 8): List<RowData> = remember(store.state, query) {
    val term = query.trim()
    (store.state.list("bookmarks") + store.state.list("history")).distinctBy { it.s("url") }
        .filter { term.isEmpty() || it.s("title").contains(term, true) || it.s("url").contains(term, true) }.take(limit)
}

@Composable
internal fun SuggestionRow(row: RowData, open: () -> Unit) {
    val host = Uri.parse(row.s("url")).host.orEmpty()
    val title = row.s("title").ifBlank { host }
    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).clickable(onClick = open).padding(horizontal = 10.dp, vertical = 9.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        SiteTile(row.s("url"), title, 38.dp)
        Column(Modifier.weight(1f)) {
            Text(title, maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodyLarge)
            if (host != title) Text(host, maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

/** The address opens where the bar was, with matching pages stacked above the keyboard. */
@Composable
internal fun AddressEditor(store: LibraryStore, url: String, initial: SearchEngine, close: () -> Unit, navigate: (String, SearchEngine) -> Boolean) {
    var engine by remember { mutableStateOf(initial) }
    var value by remember { mutableStateOf(TextFieldValue(url, selection = TextRange(0, url.length))) }
    var invalid by remember { mutableStateOf(false) }
    val focus = remember { FocusRequester() }
    val pages = rememberSuggestions(store, if (value.text == url) "" else value.text, 20)
    fun open(text: String = value.text) {
        if (navigate(text, engine)) close() else invalid = true
    }
    FullDialog(close) {
        Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
            Box(Modifier.safeDrawingPadding(), contentAlignment = Alignment.BottomCenter) {
                Column(Modifier.widthIn(max = 640.dp).fillMaxSize()) {
                    LazyColumn(Modifier.weight(1f), reverseLayout = true, contentPadding = PaddingValues(horizontal = 12.dp, vertical = 10.dp)) {
                        items(pages, key = { it.s("url") }) { row ->
                            Box(Modifier.animateItem()) { SuggestionRow(row) { open(row.s("url")) } }
                        }
                    }
                    if (invalid) Text(stringResource(R.string.enter_a_valid_url), Modifier.padding(horizontal = 30.dp, vertical = 4.dp),
                        color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall)
                    Row(Modifier.padding(start = 14.dp, end = 6.dp, top = 6.dp, bottom = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                        SoftField(value, { value = it; invalid = false }, Modifier.weight(1f).focusRequester(focus),
                            singleLine = true, isError = invalid, shape = CircleShape,
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Text, imeAction = ImeAction.Go, autoCorrectEnabled = false),
                            keyboardActions = KeyboardActions(onGo = { open() }),
                            leadingIcon = { EngineMenu(engine) { engine = it } },
                            placeholder = { Text(stringResource(R.string.explore_search), maxLines = 1) },
                            trailingIcon = {
                                if (value.text.isNotEmpty()) IconButton({ value = TextFieldValue(); invalid = false }) {
                                    Icon(Icons.Rounded.Close, stringResource(R.string.clear))
                                }
                            })
                        TextButton(close) { Text(stringResource(R.string.cancel)) }
                    }
                }
            }
        }
        LaunchedEffect(focus) { focus.requestFocus() }
    }
}
