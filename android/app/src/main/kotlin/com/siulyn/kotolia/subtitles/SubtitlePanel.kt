package com.siulyn.kotolia.subtitles

import com.siulyn.kotolia.core.cueText
import com.siulyn.kotolia.core.CueTimeline
import com.siulyn.kotolia.core.Settings
import com.siulyn.kotolia.core.get
import com.siulyn.kotolia.core.SubtitleCue
import com.siulyn.kotolia.core.MediaRecord
import com.siulyn.kotolia.core.SubtitleCommand
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.interaction.DragInteraction
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.CircleShape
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.models.supportsTranslation
import com.siulyn.kotolia.shared.Confirm
import com.siulyn.kotolia.shared.Motion
import com.siulyn.kotolia.shared.clock
import com.siulyn.kotolia.shared.keyboardCrowds
import com.siulyn.kotolia.shared.keyboardOpen
import com.siulyn.kotolia.shared.SoftField

@Composable
internal fun SubtitlePanel(
    store: LibraryStore, media: MediaRecord, timeline: CueTimeline, cursor: CueTimeline.Cursor,
    mode: String, setMode: (String) -> Unit, canSeek: Boolean, live: Boolean,
    pause: () -> Unit, seek: (Long) -> Unit, modifier: Modifier,
) {
    val rows = timeline.rows
    val offset = store.subtitleSnapshot.offsetMs
    val online = media.stream
    val list = rememberLazyListState()
    val run = store.subtitleVersion.run
    val follow = remember { store.prefs[Settings.follow] }
    var browsing by rememberSaveable { mutableStateOf(false) }
    var searching by rememberSaveable { mutableStateOf(false) }
    var query by rememberSaveable { mutableStateOf("") }
    var jump by remember { mutableStateOf<Int?>(null) }
    var menu by remember { mutableStateOf(false) }
    var action by remember(run) { mutableIntStateOf(0) }
    var selected by remember(run) { mutableStateOf<SubtitleCue?>(null) }
    val focus = remember { FocusRequester() }
    val files = rememberStudioFiles(store, media, mode)
    // The offer to translate stands where the languages are switched afterwards.
    val offer = rows.isNotEmpty() && !timeline.bilingual && !store.captionActive && !store.subtitleVersion.resumable &&
        store.subtitleVersion.needsTranslation && store.supportsTranslation && store.cloud.paused(store.subtitleSnapshot, store.target) == null
    val filtered = remember(timeline, query, searching) { if (searching) timeline.search(query) else rows }
    val highlighted = cursor.active.map { rows[it] }
    val first = cursor.active.firstOrNull()
    BackHandler(searching) { searching = false }
    LaunchedEffect(list) {
        list.interactionSource.interactions.collect { if (it is DragInteraction.Start) browsing = true }
    }
    LaunchedEffect(jump) {
        jump?.let {
            if (rows.isNotEmpty()) list.glideTo(it.coerceIn(rows.indices))
            jump = null
        }
    }
    // Follow the line itself. While subtitles are being generated its place in the list keeps changing.
    val spoken = first?.let { rows[it].id }
    val following = follow && !browsing && !searching && !menu && action == 0 && jump == null
    val order = remember(timeline) { rows.map { it.id } }
    val latest by rememberUpdatedState(order)
    var held by remember(run) { mutableStateOf<Long?>(null) }
    LaunchedEffect(spoken, following, run) {
        if (!following || spoken == null) return@LaunchedEffect
        held = null
        val index = latest.indexOf(spoken)
        if (index < 0) return@LaunchedEffect
        list.glideTo(index)
        // Lines may have arrived during the glide.
        latest.indexOf(spoken).takeIf { it >= 0 && it != index }?.let { list.keepAt(it) }
        held = spoken
    }
    // New lines and arriving translations move the current one. Put it back at once instead of playing the glide again.
    LaunchedEffect(timeline) {
        val line = held
        if (!following || line == null || spoken != null && spoken != line) return@LaunchedEffect
        val index = order.indexOf(line)
        if (index >= 0) list.keepAt(index)
    }
    fun showAction(item: Int, row: SubtitleCue? = null) {
        if (item == R.string.edit_subtitle || item == R.string.regenerate_line) pause()
        selected = row
        action = item
    }
    val tight = searching && keyboardCrowds()
    Column(modifier) {
        if (!tight) Row(Modifier.fillMaxWidth().padding(top = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.weight(1f)) {
                if (timeline.bilingual) LanguageSwitch(mode, setMode, Modifier.fillMaxWidth().widthIn(max = 300.dp))
                else Text(stringResource(if (rows.isEmpty()) R.string.subtitles else R.string.line_by_line),
                    Modifier.padding(start = 8.dp), style = MaterialTheme.typography.titleLarge, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            if (offer) TranslateOffer(store.canEditStudio) { showAction(R.string.continue_translation) }
            Spacer(Modifier.width(12.dp))
            if (rows.isNotEmpty()) {
                val restore = !searching && query.isNotEmpty()
                IconButton({ searching = !searching }, Modifier.testTag("subtitle.search")) {
                    Icon(if (restore) Icons.Rounded.History else if (searching) Icons.Rounded.SearchOff else Icons.Rounded.Search,
                        stringResource(if (restore) R.string.restore_search else if (searching) R.string.close_search
                            else R.string.search_subtitles))
                }
            }
            StudioMenu(store, media, rows, mode, setMode) { showAction(R.string.edit_subtitle) }
        }
        // The progress makes way for the search field and its matches while the keyboard is open.
        if (!searching || !keyboardOpen()) CaptionActions(store, (online && live && !store.subtitleVersion.needsTranslation),
            translate = !offer && !timeline.dual, ::showAction)
        AnimatedVisibility(searching && rows.isNotEmpty(),
            enter = expandVertically(tween(Motion.Emphasis), expandFrom = Alignment.Top) + fadeIn(),
            exit = shrinkVertically(tween(Motion.Emphasis), shrinkTowards = Alignment.Top) + fadeOut()) {
            SoftField(
                query, { query = it }, Modifier.fillMaxWidth().padding(top = if (tight) 0.dp else 12.dp).focusRequester(focus),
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
        Box(Modifier.fillMaxWidth().weight(1f)) {
            LazyColumn(
                Modifier.fillMaxSize().dissolve().testTag("subtitle.list"), state = list,
                contentPadding = PaddingValues(top = 14.dp, bottom = 220.dp),
            ) {
                if (rows.isEmpty()) item {
                    val hint = stringResource(when {
                        store.pictureCues.isNotEmpty() -> R.string.picture_subtitle_hint
                        store.subtitleSnapshot.heardNothing -> R.string.silent_video_hint
                        online -> R.string.online_subtitle_hint
                        else -> R.string.subtitle_import_hint
                    })
                    if (store.subtitleSnapshot.isLoaded && !store.captionActive && !store.subtitleVersion.resumable)
                        EmptyScript(hint, store.subtitleSnapshot.heardNothing, store.canEditStudio, { showAction(R.string.create_subtitles) }, files.load)
                } else if (filtered.isEmpty()) item {
                    Text(stringResource(R.string.no_subtitle_matches), Modifier.padding(10.dp), color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                itemsIndexed(filtered, key = { _, row -> row.id }) { index, row ->
                    CueRow(store, row, offset, row in highlighted, canSeek, mode, row.cueText(timeline.dual),
                        named = timeline.conversation && (index == 0 || filtered[index - 1].speaker != row.speaker),
                        browsing = browsing || searching, modifier = if (store.captionActive) Modifier else Modifier.animateItem(), seek = {
                            browsing = false
                            searching = false
                            seek(it)
                        }, onMenu = { menu = it }) { item -> showAction(item, row) }
                }
            }
            androidx.compose.animation.AnimatedVisibility(rows.isNotEmpty() && !searching && (browsing || !follow),
                Modifier.align(Alignment.BottomCenter).padding(bottom = 14.dp),
                enter = fadeIn() + slideInVertically { it / 2 }, exit = fadeOut() + slideOutVertically { it / 2 }) {
                Button({
                    searching = false
                    browsing = false
                    jump = cursor.nearest
                    if (cursor.active.isEmpty()) cursor.nearest?.let { index ->
                        val time = (rows[index].startMs + offset).coerceAtLeast(0)
                        val label = if (time >= store.playbackMs) R.string.next_caption else R.string.last_caption
                        store.note = store.localizedContext.getString(label, clock(time))
                    }
                }, Modifier.heightIn(min = 48.dp).testTag("subtitle.locate"), shape = CircleShape,
                    colors = ButtonDefaults.buttonColors(Color.White, Color(0xFF06182E)), elevation = ButtonDefaults.buttonElevation(8.dp)) {
                    Icon(Icons.Rounded.MyLocation, null, Modifier.size(18.dp))
                    Spacer(Modifier.width(8.dp))
                    Text(stringResource(R.string.locate_cue))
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
        R.string.edit_subtitle -> EditCue(store, row?.id, rows, store.playbackMs - offset, close)
        R.string.regenerate_line -> if (row != null) RegenerateDialog(store, row, online, close)
        R.string.retranslate_line -> if (row != null) TranslationDialog(store, TranslationMode.Line, row, close)
        R.string.clear_line -> if (row != null) Confirm(
            stringResource(R.string.clear_line_title), stringResource(R.string.clear_line_hint),
            stringResource(R.string.clear), close,
        ) { store.applySubtitle(SubtitleCommand.ClearCue(row.id)) }
        R.string.undo_translation -> LaunchedEffect(row) {
            if (row != null) store.applySubtitle(SubtitleCommand.UndoCue(row.id))
            close()
        }
    }
}

@Composable
private fun CaptionActions(store: LibraryStore, create: Boolean, translate: Boolean, show: (Int, SubtitleCue?) -> Unit) {
    val status = captionStatus(store)
    val failure = store.cloud.paused(store.subtitleSnapshot, store.target)
    val partial = store.subtitleVersion.resumable
    val unfinished = translate && store.subtitleVersion.needsTranslation && store.supportsTranslation
    // A finished script needs no caption about itself.
    if (!store.captionActive && failure == null && !unfinished && !create && !partial) return
    if (!store.captionActive && failure == null && !create && (partial || store.subtitleVersion.translation.isNotEmpty())) {
        val snapshot = store.subtitleSnapshot
        val done = if (partial) snapshot.recognizedMs else snapshot.translatedCount
        val total = if (partial) snapshot.plannedMs else snapshot.requiredCount
        RestCard(stringResource(if (partial) R.string.subtitles_paused else R.string.translation_paused),
            if (partial && total > 0) clock(done) + " / " + clock(total) else if (partial) "" else stringResource(R.string.translated_count, done, total),
            done.toFloat() / total.coerceAtLeast(1), stringResource(R.string.resume), if (partial) "subtitle.resume" else "subtitle.translate",
            store.canEditStudio) { show(if (partial) R.string.resume_subtitles else R.string.continue_translation, null) }
        return
    }
    Row(Modifier.fillMaxWidth().padding(top = 10.dp).background(Color.White.copy(.08f), RoundedCornerShape(20.dp))
        .padding(start = 14.dp, top = 6.dp, end = 8.dp, bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        if (store.captionActive) ListeningBars()
        if (store.captionActive) Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(status, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            if (store.captionActive) {
                val layers = if (store.downloadingPack) null else captionLayers(store)
                if (layers != null) CaptionMeter(layers.translatedShare, layers.heardShare)
                else captionFraction(store)?.let { CaptionMeter(it) }
                AnimatedVisibility(layers?.translating == true) {
                    Text(stringResource(R.string.translated_count, layers?.translated ?: 0, layers?.required ?: 0),
                        style = MaterialTheme.typography.bodySmall, color = Color.White.copy(.7f))
                }
            }
        }
        when {
            store.captionActive -> FilledTonalButton(rememberStopCaptions(store), Modifier.heightIn(min = 40.dp).testTag("subtitle.stop"),
                enabled = !store.stopping, shape = CircleShape, contentPadding = PaddingValues(horizontal = 16.dp),
                colors = ButtonDefaults.filledTonalButtonColors(Color.White.copy(.12f), MaterialTheme.colorScheme.primary)) {
                Text(stringResource(if (store.captionsCanRest) R.string.pause else R.string.stop))
            }
            failure != null -> FilledTonalButton({
                val line = failure.cue?.let { cue -> store.timeline.rows.find { it.id == cue } }
                if (line != null) show(R.string.retranslate_line, line)
                else show(R.string.continue_translation, null)
            }, Modifier.testTag("subtitle.retry"), enabled = store.canEditStudio) {
                Text(stringResource(R.string.cloud_retry))
            }
            create -> FilledTonalButton({ show(R.string.create_subtitles, null) }, Modifier.testTag("subtitle.create"),
                enabled = store.canEditStudio) {
                Text(stringResource(R.string.create_subtitles))
            }
            unfinished -> FilledTonalButton({ show(R.string.continue_translation, null) }, Modifier.testTag("subtitle.translate"),
                enabled = store.canEditStudio) {
                Text(stringResource(R.string.translate))
            }
        }
    }
}
