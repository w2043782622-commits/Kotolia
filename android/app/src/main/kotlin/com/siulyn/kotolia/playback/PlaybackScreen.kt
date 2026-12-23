package com.siulyn.kotolia.playback

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInWindow
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.testTagsAsResourceId
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.library.updateCover
import com.siulyn.kotolia.models.autoTranslateCurrent
import com.siulyn.kotolia.library.withoutVideoExtension
import com.siulyn.kotolia.shared.keyboardCrowds
import com.siulyn.kotolia.shared.keyboardOpen
import com.siulyn.kotolia.shared.sizeText
import com.siulyn.kotolia.subtitles.GenerationDialog
import com.siulyn.kotolia.subtitles.SubtitlePanel
import com.siulyn.kotolia.subtitles.captionStatus
import com.siulyn.kotolia.subtitles.rememberStudioFiles
import com.siulyn.kotolia.shared.SoftAlert

@Composable
internal fun PlaybackScreen(store: LibraryStore, media: RowData, options: PlayerOptions) =
    FilmRoom(store, media) { Playback(store, media, options) }

@Composable
private fun Playback(store: LibraryStore, media: RowData, options: PlayerOptions) {
    if (media.s("waitingForCache").isNotEmpty()) {
        LaunchedEffect(Unit) { store.openingCover = null }
        BackHandler { store.close() }
        Box(Modifier.fillMaxSize().safeDrawingPadding()) {
            IconButton({ store.close() }) {
                Icon(Icons.AutoMirrored.Rounded.ArrowBack, stringResource(R.string.back))
            }
            CircularProgressIndicator(Modifier.align(Alignment.Center))
        }
        return
    }
    val session = rememberPlaybackSession(store, media)
    val player = session.player
    val view = store.studio
    val timeline = store.timeline
    // The library count is available immediately. Resolve embedded tracks once, without
    // overriding a manual fullscreen choice or moving the player during generation.
    val loaded = view.has("rows")
    val hasSubtitles = timeline.rows.isNotEmpty() || store.pictureCues.isNotEmpty() ||
        (!loaded && media.optInt("tracks") > 0)
    LaunchedEffect(media.s("id"), loaded) {
        options.defaultFullscreen = !hasSubtitles
    }
    val offset = view.optLong("offset")
    val cursor by remember(session, timeline.index, offset) {
        val index = timeline.index
        derivedStateOf { index.at(session.position, offset) }
    }
    val fullscreen = options.fullscreen
    val fold = playerFold()
    val panel = rememberSaveableStateHolder()
    val liveRow = if (store.webLive && store.previousWebRun != null &&
        store.previousWebRun != view.s("run")) timeline.rows.lastOrNull() else null
    var recent by remember { mutableStateOf(false) }
    LaunchedEffect(liveRow?.optLong("start"), liveRow?.s("translation")) {
        recent = liveRow != null
        kotlinx.coroutines.delay(5500)
        recent = false
    }
    val captions = if (store.webLive) {
        if (recent && liveRow != null && player.isPlaying)
            captionParts(listOf(liveRow), options.mode.takeUnless { it == "hidden" } ?: "bilingual", timeline.dual, store::coreLabel)
        else emptyList()
    } else remember(timeline, cursor, options.mode) {
        captionParts(cursor.active.map { timeline.rows[it] }, options.mode, timeline.dual, store::coreLabel)
    }
    FullscreenWindow(player, options, fold != null)
    val back: () -> Unit = {
        when {
            options.adjusting -> options.lockBox()
            fullscreen && hasSubtitles -> options.exitFullscreen()
            else -> store.close()
        }
    }
    BackHandler(onBack = back)
    var prompt by remember(hasSubtitles) { mutableStateOf(false) }
    val files = rememberStudioFiles(store, media, options.mode)
    fun captionsAction() {
        when {
            hasSubtitles -> options.toggleCaptions()
            store.captionActive -> options.exitFullscreen()
            !store.canEditStudio -> store.note = store.message(R.string.wait_for_the_current_task_to_finish)
            else -> prompt = true
        }
    }
    if (prompt) {
        GenerationDialog(store, media.s("kind") == "online_stream", { prompt = false },
            importFile = files.load, onStart = { if (options.mode == "hidden") options.toggleCaptions() })
    }
    if (store.autoOffer.isNotEmpty()) SubtitleOffer(store)
    val opening = store.openingCover
    CoverTransition(opening, player, fullscreen, finish = {
        if (store.openingCover === opening) store.openingCover = null
    }) { destination ->
        FilmGlow(store, media, fullscreen)
        // The keyboard belongs to the subtitles and passes in front of the picture. Held sideways, the title makes way too.
        val crowded = keyboardCrowds()
        Column(Modifier.fillMaxSize().semantics { testTagsAsResourceId = true }
            .windowInsetsPadding(WindowInsets.safeDrawing.exclude(WindowInsets.ime))
            .padding(horizontal = if (fullscreen) 0.dp else 12.dp)) {
            if (!fullscreen && !crowded) Row(Modifier.padding(vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                IconButton({ store.close() }) { Icon(Icons.AutoMirrored.Rounded.ArrowBack, stringResource(R.string.back)) }
                Text(media.s("title").withoutVideoExtension(), Modifier.weight(1f).padding(horizontal = 6.dp), style = MaterialTheme.typography.titleMedium,
                    textAlign = TextAlign.Center, fontWeight = FontWeight.Bold,
                    maxLines = 1, overflow = TextOverflow.Ellipsis)
                PlayerFavorite(store, media)
                PlayerDownload(store, media, session)
            }
            if (session.failed) Text(stringResource(R.string.playback_failed), color = MaterialTheme.colorScheme.error)
            var origin by remember { mutableStateOf(Offset.Zero) }
            BoxWithConstraints(Modifier.fillMaxSize().onGloballyPositioned { origin = it.positionInWindow() }) {
                val pane = PlayerPane.calculate(maxWidth, maxHeight, fullscreen, fold, origin, LocalDensity.current)
                val viewport = Modifier.size(pane.width, pane.height)
                PlayerSurface(
                    session, options, captions, store.pictureCues, hasSubtitles, if (fullscreen) captionStatus(store, compact = true) else "",
                    (if (fullscreen) viewport else viewport.shadow(22.dp, RoundedCornerShape(18.dp)).clip(RoundedCornerShape(18.dp))).then(destination),
                    back, ::captionsAction,
                )
                if (!fullscreen) panel.SaveableStateProvider("subtitles") {
                    Column(Modifier.fillMaxSize().padding(start = pane.panelLeft, top = pane.panelTop).imePadding()) {
                        if (!keyboardOpen()) PlayerEpisodes(store, media, options)
                        SubtitlePanel(store, media, timeline, cursor, options.mode, options::display, session.seekable, session.live,
                            player::pause, { player.seekTo(it); player.play() }, Modifier.weight(1f))
                    }
                }
                PlayerDrawer(options, if (fold != null) viewport else Modifier.fillMaxSize(), hasSubtitles = hasSubtitles, actions = {
                    PlayerFavorite(store, media)
                    PlayerDownload(store, media, session)
                }, cover = if (session.live || store.media.none { it.s("id") == media.s("id") }) null else ({
                    val view = options.texture.get()
                    val image = if (view != null && view.isAvailable && view.width > 0 && view.height > 0 && player.videoSize.width > 0) {
                        val scale = 720f / maxOf(view.width, view.height)
                        runCatching { view.getBitmap((view.width * scale).toInt(), (view.height * scale).toInt()) }.getOrNull()
                    } else null
                    store.updateCover(media.s("id")) { image }
                })) { PlayerEpisodes(store, media, options) }
            }
        }
    }
}

@Composable
internal fun SubtitleOffer(store: LibraryStore) {
    val size = sizeText(store.autoOffer.sumOf { it.optLong("size") })
    SoftAlert(
        onDismissRequest = { store.resolveOffer(false) },
        title = { Text(stringResource(R.string.download_offline_subtitle_models)) },
        text = {
            if (store.autoOffer.all { it.s("category") == "translation" })
                Text(stringResource(R.string.translation_download_size, size))
            else if (store.cloud.enabled && store.autoTranslateCurrent)
                Text(stringResource(R.string.cloud_auto_download, size, store.cloud.profile?.name.orEmpty()))
            else Text(stringResource(R.string.auto_download_size, size))
        },
        confirmButton = { TextButton({ store.resolveOffer(true) }) { Text(stringResource(R.string.download_and_start)) } },
        dismissButton = { TextButton({ store.resolveOffer(false) }) { Text(stringResource(R.string.not_now)) } },
    )
}
