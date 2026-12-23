package com.siulyn.kotolia.app

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.browser.Browser
import com.siulyn.kotolia.browser.Explore
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.library.Library
import com.siulyn.kotolia.library.copyVideo
import com.siulyn.kotolia.library.importVideo
import com.siulyn.kotolia.playback.PlaybackScreen
import com.siulyn.kotolia.playback.rememberPlayerOptions
import com.siulyn.kotolia.settings.Settings
import com.siulyn.kotolia.shared.Confirm
import com.siulyn.kotolia.shared.LocalBackdrop
import com.siulyn.kotolia.shared.LocalDockInset
import com.siulyn.kotolia.shared.LocalPageBackdrop
import com.siulyn.kotolia.shared.TabFade
import com.siulyn.kotolia.shared.backdropSource
import com.siulyn.kotolia.shared.rememberBackdrop
import kotlinx.coroutines.*

@Composable
internal fun Shell(store: LibraryStore) {
    val picker =
        rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) {
            if (it != null) store.importVideo(it)
        }
    val open = { picker.launch(arrayOf("video/*")) }
    val tabs = rememberSaveableStateHolder()
    val colors = MaterialTheme.colorScheme
    Surface(Modifier.fillMaxSize(), color = colors.background) {
        Box(Modifier.fillMaxSize()) {
            val media = store.selected
            val page = store.tabs.current
            val playing = media != null && store.webCaptionSource.isEmpty()
            if (!playing && page != null) key(page) {
                Browser(store, page) { destination ->
                    // Explore opens at its root even when a bookmark or history list was saved.
                    if (destination == 0) tabs.removeState(0)
                    store.tab = destination
                    store.tabs.select(null)
                }
            } else if (!playing || store.openingCover != null) Box(Modifier.fillMaxSize().imePadding()) {
                val backdrop = rememberBackdrop()
                var inset by remember { mutableStateOf(84.dp) }
                val keyboard = WindowInsets.ime.getBottom(LocalDensity.current) > 0
                CompositionLocalProvider(LocalDockInset provides if (keyboard) 0.dp else inset, LocalPageBackdrop provides backdrop) {
                    Box(Modifier.fillMaxSize().backdropSource(backdrop).background(colors.background)) {
                        TabFade(store.tab) { tab ->
                            tabs.SaveableStateProvider(tab) {
                                // The library fills the screen with its picture and keeps clear of the edges itself.
                                val page = if (tab == 1) Modifier.fillMaxSize() else Modifier.fillMaxSize().windowInsetsPadding(
                                    WindowInsets.safeDrawing.only(WindowInsetsSides.Horizontal + WindowInsetsSides.Top))
                                Box(page) {
                                    when (tab) {
                                        0 -> Explore(store)
                                        1 -> Library(store, open)
                                        else -> Settings(store)
                                    }
                                }
                            }
                        }
                    }
                }
                if (!keyboard) CompositionLocalProvider(LocalBackdrop provides backdrop) {
                    NavigationDock(store.tab, { store.tab = it }, { inset = it }, Modifier.align(Alignment.BottomCenter))
                }
            }
            if (playing && media != null) {
                val options = rememberPlayerOptions(store)
                key(media.s("id")) {
                    PlaybackScreen(store, media, options)
                }
            }
            store.copyOffer?.takeIf { store.busy.isEmpty() }?.let { uri ->
                Confirm(stringResource(R.string.confirm_copy_video), stringResource(R.string.copy_video_reason), stringResource(R.string.copy),
                    { store.copyOffer = null }) { store.copyVideo(uri) }
            }
            if (store.note.isNotEmpty()) {
                LaunchedEffect(store.note) {
                    delay(3500)
                    store.note = ""
                }
                Surface(
                    Modifier.align(Alignment.TopCenter)
                        .statusBarsPadding()
                        .padding(12.dp)
                        .clickable { store.note = "" },
                    // Over a film the notice takes the colour of a dark room, not of the app outside.
                    color = if (playing) Color(0xF01B1716) else colors.inverseSurface,
                    shape = RoundedCornerShape(24.dp),
                ) {
                    Text(
                        store.note,
                        Modifier.padding(16.dp),
                        color = if (playing) Color.White else colors.inverseOnSurface,
                        maxLines = 3,
                    )
                }
            }
        }
    }
}
