package com.siulyn.kotolia.subtitles

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.interaction.DragInteraction
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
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
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.models.supportsTranslation
import com.siulyn.kotolia.shared.Confirm
import com.siulyn.kotolia.shared.Motion
import com.siulyn.kotolia.shared.clock

@Composable
internal fun SubtitlePanel(
    store: LibraryStore, media: RowData, timeline: CueTimeline, cursor: CueTimeline.Cursor,
    mode: String, setMode: (String) -> Unit, canSeek: Boolean, live: Boolean,
    pause: () -> Unit, seek: (Long) -> Unit, modifier: Modifier,
) {
    val rows = timeline.rows
    val offset = store.studio.optLong("offset")
    val online = media.s("kind") == "online_stream"
    val list = rememberLazyListState()
    val run = store.studio.s("run")
    val follow = remember { store.prefs.getBoolean("follow", true) }
    var browsing by rememberSaveable { mutableStateOf(false) }
    var searching by rememberSaveable { mutableStateOf(false) }
    var query by rememberSaveable { mutableStateOf("") }
    var jump by remember { mutableStateOf<Int?>(null) }
    var menu by remember { mutableStateOf(false) }
    var action by remember(run) { mutableIntStateOf(0) }
    var selected by remember(run) { mutableStateOf<RowData?>(null) }
    val focus = remember { FocusRequester() }
    val filtered = remember(timeline, query, searching) { if (searching) timeline.search(query) else rows }
    val highlighted = cursor.active.map { rows[it] }
    val first = cursor.active.firstOrNull()
    BackHandler(searching) { searching = false }
    LaunchedEffect(list) {
        list.interactionSource.interactions.collect { if (it is DragInteraction.Start) browsing = true }
    }
    LaunchedEffect(jump) {
        jump?.let {
            if (rows.isNotEmpty()) list.scrollToItem(it.coerceIn(rows.indices))
            jump = null
        }
    }
    LaunchedEffect(first, follow, browsing, searching, menu, action, run) {
        if (follow && !browsing && !searching && !menu && action == 0 && first != null && jump == null) {
            val visible = list.layoutInfo.visibleItemsInfo.firstOrNull { it.index == first }
            if (visible == null || visible.offset < 0 ||
                visible.offset + visible.size > list.layoutInfo.viewportEndOffset) list.scrollToItem(first)
        }
    }
    fun showAction(item: Int, row: RowData? = null) {
        if (item == R.string.edit_subtitle || item == R.string.regenerate_line) pause()
        selected = row
        action = item
    }
    Column(modifier) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Row(Modifier.weight(1f).padding(start = 5.dp), verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(9.dp)) {
                Text(stringResource(if (rows.isEmpty()) R.string.subtitles else R.string.line_by_line),
                    Modifier.weight(1f, fill = false), style = MaterialTheme.typography.titleLarge,
                    fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (rows.isNotEmpty()) Text(stringResource(R.string.cue_position,
                    (first ?: cursor.nearest ?: 0) + 1, rows.size), style = MaterialTheme.typography.labelLarge,
                    color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
            }
            if (rows.isNotEmpty()) {
                IconButton({
                    searching = false
                    browsing = false
                    jump = cursor.nearest
                    if (cursor.active.isEmpty()) cursor.nearest?.let { index ->
                        val time = (rows[index].getLong("start") + offset).coerceAtLeast(0)
                        val label = if (time >= store.playbackMs) R.string.next_caption else R.string.last_caption
                        store.note = store.localizedContext.getString(label, clock(time))
                    }
                }, Modifier.testTag("subtitle.locate")) {
                    Icon(Icons.Rounded.MyLocation, stringResource(R.string.locate_cue),
                        tint = if (browsing || searching) MaterialTheme.colorScheme.primary else LocalContentColor.current)
                }
                val restore = !searching && query.isNotEmpty()
                IconButton({ searching = !searching }, Modifier.testTag("subtitle.search")) {
                    Icon(if (restore) Icons.Rounded.History else if (searching) Icons.Rounded.SearchOff else Icons.Rounded.Search,
                        stringResource(if (restore) R.string.restore_search else if (searching) R.string.close_search
                            else R.string.search_subtitles))
                }
            }
            StudioMenu(store, media, rows, mode, setMode) { showAction(R.string.edit_subtitle) }
        }
        HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = .55f))
        if (media.s("preview").isNotEmpty() && store.saving?.endpoint == media.s("preview") && store.downloadPercent < 100)
            Text(stringResource(R.string.video_progress, store.downloadPercent), style = MaterialTheme.typography.labelMedium)
        CaptionActions(store, rows.isEmpty() || (online && live && !store.studio.optBoolean("needsTranslation")),
            ::showAction)
        AnimatedVisibility(searching && rows.isNotEmpty(),
            enter = expandVertically(tween(Motion.Emphasis), expandFrom = Alignment.Top) + fadeIn(),
            exit = shrinkVertically(tween(Motion.Emphasis), shrinkTowards = Alignment.Top) + fadeOut()) {
            OutlinedTextField(
                query, { query = it }, Modifier.fillMaxWidth().focusRequester(focus),
                placeholder = { Text(stringResource(R.string.search_subtitles)) },
                singleLine = true, shape = RoundedCornerShape(20.dp),
                leadingIcon = { Icon(Icons.Rounded.Search, null) },
                trailingIcon = {
                    if (query.isNotEmpty()) IconButton({ query = "" }) {
                        Icon(Icons.Rounded.Close, stringResource(R.string.clear_search))
                    }
                },
            )
            LaunchedEffect(Unit) { focus.requestFocus() }
        }
        LazyColumn(
            Modifier.fillMaxWidth().weight(1f).testTag("subtitle.list"), state = list,
            verticalArrangement = Arrangement.spacedBy(8.dp), contentPadding = PaddingValues(vertical = 8.dp),
        ) {
            if (filtered.isEmpty()) item {
                Text(
                    stringResource(when {
                        rows.isNotEmpty() -> R.string.no_subtitle_matches
                        online -> R.string.online_subtitle_hint
                        else -> R.string.subtitle_import_hint
                    }),
                    style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            items(filtered, key = { it.getLong("id") }) { row ->
                CueRow(store, row, offset, row in highlighted, canSeek, {
                    browsing = false
                    searching = false
                    seek(it)
                }, { menu = it }) { item ->
                    showAction(item, row)
                }
            }
        }
    }
    val close = { action = 0; selected = null }
    val row = selected
    when (action) {
        R.string.create_subtitles -> GenerationDialog(store, online, close)
        R.string.resume_subtitles -> GenerationDialog(store, online, close, resume = true)
        R.string.continue_translation -> TranslationDialog(store, TranslationMode.Continue, close = close)
        R.string.edit_subtitle -> EditCue(store, row?.getLong("id"), rows, store.playbackMs - offset, close)
        R.string.regenerate_line -> if (row != null) RegenerateDialog(store, row, online, close)
        R.string.retranslate_line -> if (row != null) TranslationDialog(store, TranslationMode.Line, row, close)
        R.string.clear_line -> if (row != null) Confirm(
            stringResource(R.string.clear_line_title), stringResource(R.string.clear_line_hint),
            stringResource(R.string.clear), close,
        ) { store.studioAction("clearCueTranslation", "cue" to row.getLong("id")) }
        R.string.undo_translation -> LaunchedEffect(row) {
            if (row != null) store.studioAction("undoCueTranslation", "cue" to row.getLong("id"))
            close()
        }
    }
}

@Composable
private fun CaptionActions(store: LibraryStore, create: Boolean, show: (Int, RowData?) -> Unit) {
    val status = captionStatus(store)
    val failure = store.cloud.paused(store.studio, store.target)
    val partial = store.studio.optBoolean("watch")
    val translate = store.studio.optBoolean("needsTranslation") && store.supportsTranslation
    if (status.isEmpty() && !translate && !create && !partial) return
    Row(Modifier.fillMaxWidth().padding(start = 5.dp, top = 5.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(status, Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
        when {
            store.captionActive -> TextButton(rememberStopCaptions(store), Modifier.testTag("subtitle.stop"), enabled = !store.stopping) {
                Text(stringResource(if (store.downloadingPack) R.string.pause else R.string.stop))
            }
            failure != null -> FilledTonalButton({
                val line = failure.cue?.let { cue -> store.studio.list("rows").find { it.getLong("id") == cue } }
                if (line != null) show(R.string.retranslate_line, line)
                else show(R.string.continue_translation, null)
            }, Modifier.testTag("subtitle.retry"), enabled = store.canEditStudio) {
                Text(stringResource(R.string.cloud_retry))
            }
            partial -> FilledTonalButton({ show(R.string.resume_subtitles, null) }, Modifier.testTag("subtitle.resume"),
                enabled = store.canEditStudio) { Text(stringResource(R.string.resume)) }
            create -> FilledTonalButton({ show(R.string.create_subtitles, null) }, Modifier.testTag("subtitle.create"),
                enabled = store.canEditStudio) {
                Text(stringResource(R.string.create_subtitles))
            }
            translate -> FilledTonalButton({ show(R.string.continue_translation, null) }, Modifier.testTag("subtitle.translate"),
                enabled = store.canEditStudio) {
                Text(stringResource(if (store.studio.s("translation").isEmpty()) R.string.translate else R.string.resume))
            }
        }
    }
}
