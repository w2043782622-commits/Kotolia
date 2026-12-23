package com.siulyn.kotolia.browser

import android.net.Uri
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.*
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowForward
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.shared.*
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

@Composable
internal fun ExploreHome(store: LibraryStore, draft: MutableState<String>, inline: Boolean, open: (ExplorePage) -> Unit) {
    // A draft survives posture changes in memory only.
    var input by draft
    var invalid by remember { mutableStateOf(false) }
    var engine by remember { mutableStateOf(store.defaultEngine()) }
    fun go() {
        val url = store.destination(input.trim(), engine)
        if (url == null) invalid = true
        else if (videoPattern.containsMatchIn(url))
            store.watch(url, Uri.parse(url).lastPathSegment ?: store.message(R.string.web_video))
        else store.tabs.open(url)
    }
    var switching by remember { mutableStateOf(false) }
    if (switching) TabSwitcher(store.tabs) { switching = false }
    val dark = MaterialTheme.colorScheme.background.luminance() < .5f
    val halo = if (dark) Color(0xFF1E4672) else Color(0xFFC4E3FF)
    BoxWithConstraints(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
        val mascot = (maxHeight - 100.dp).coerceIn(0.dp, 138.dp)
        val typing = input.isNotBlank()
        // The mascot and the field sit at the optical centre and make way for matches while typing.
        val top by animateDpAsState(if (typing || maxHeight < 480.dp) 8.dp else maxHeight * .23f, spring(.85f, 320f), label = "Start page")
        val shown = rememberScrollState()
        Column(Modifier.widthIn(max = 560.dp).fillMaxSize().verticalScroll(shown).drawBehind {
            if (mascot < 60.dp) return@drawBehind
            // A pale moon behind her, as in the films' own skies.
            val centre = Offset(size.width / 2, top.toPx() + mascot.toPx() * .56f)
            val radius = mascot.toPx() * 1.02f
            drawCircle(Brush.radialGradient(listOf(halo.copy(.55f), halo.copy(0f)), centre, radius * 1.9f), radius * 1.9f, centre)
            drawCircle(Brush.verticalGradient(listOf(halo, halo.copy(.12f)), centre.y - radius, centre.y + radius), radius, centre)
        }.padding(top = top, bottom = LocalDockInset.current + 20.dp)) {
            MascotField(mascot) { Row(Modifier.padding(horizontal = 20.dp).fillMaxWidth().shadow(10.dp, CircleShape,
                ambientColor = Color(0xFF0F5CB0).copy(.25f), spotColor = Color(0xFF0F5CB0).copy(.28f))
                .background(if (dark) MaterialTheme.colorScheme.surfaceContainerHighest else MaterialTheme.colorScheme.surface, CircleShape), verticalAlignment = Alignment.CenterVertically) {
                TextField(input, { input = it; invalid = false }, Modifier.weight(1f).heightIn(min = 62.dp),
                    placeholder = { Text(stringResource(R.string.explore_search), maxLines = 1, overflow = TextOverflow.Ellipsis) },
                    singleLine = true, isError = invalid, colors = TextFieldDefaults.colors(
                        focusedContainerColor = Color.Transparent, unfocusedContainerColor = Color.Transparent, errorContainerColor = Color.Transparent,
                        focusedIndicatorColor = Color.Transparent, unfocusedIndicatorColor = Color.Transparent, errorIndicatorColor = Color.Transparent),
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Text, imeAction = ImeAction.Go, autoCorrectEnabled = false),
                    keyboardActions = KeyboardActions(onGo = { go() }),
                    leadingIcon = { Box(Modifier.padding(start = 6.dp)) { EngineMenu(engine) { engine = it } } },
                    trailingIcon = if (input.isBlank()) null else ({
                        IconButton({ input = ""; invalid = false }) { Icon(Icons.Rounded.Close, stringResource(R.string.clear)) }
                    }))
                androidx.compose.animation.AnimatedVisibility(input.isNotBlank()) {
                    FilledIconButton(::go, Modifier.padding(end = 8.dp)) {
                        Icon(Icons.AutoMirrored.Rounded.ArrowForward, stringResource(R.string.go))
                    }
                }
            } }
            if (invalid) Text(stringResource(R.string.browser_address_error), Modifier.padding(horizontal = 32.dp, vertical = 8.dp),
                color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall)
            if (typing) Column(Modifier.padding(horizontal = 12.dp, vertical = 14.dp)) {
                rememberSuggestions(store, input).forEach { SuggestionRow(it) { store.tabs.open(it.s("url")) } }
            } else if (inline) HomeLinks(store)
        }
        Box(Modifier.align(Alignment.TopEnd).padding(end = 8.dp, top = 4.dp)) { Collections(store, open) { switching = true } }
    }
}

/** Everything kept in the browser, behind one button. */
@Composable
private fun Collections(store: LibraryStore, open: (ExplorePage) -> Unit, tabs: () -> Unit) {
    var shown by remember { mutableStateOf(false) }
    val count = store.tabs.pages.size
    IconButton({ shown = true }) { Icon(Icons.Rounded.Menu, stringResource(R.string.more)) }
    PopMenu(shown, { shown = false }) {
        @Composable
        fun entry(icon: ImageVector, title: Int, trailing: String? = null, action: () -> Unit) = PopMenuItem(
            { Text(stringResource(title)) }, { shown = false; action() }, leadingIcon = { Icon(icon, null) },
            trailingIcon = trailing?.let { { Text(it, color = MaterialTheme.colorScheme.onSurfaceVariant) } })
        if (store.tabs.showOnHome && count > 0) entry(Icons.Rounded.Tab, R.string.browser_tabs, count.toString(), tabs)
        entry(Icons.Rounded.Bookmark, R.string.bookmarks) { open(ExplorePage.Bookmarks) }
        entry(Icons.Rounded.PlayCircle, R.string.play_history) { open(ExplorePage.Playback) }
        entry(Icons.Rounded.History, R.string.recent_pages) { open(ExplorePage.History) }
    }
}

/** The mascot rises from behind the search field, then rests her hands on its edge. She hops when tapped. */
@Composable
private fun MascotField(room: Dp, field: @Composable () -> Unit) {
    // Without room for her the field keeps its place in the composition. Moving it would drop its focus,
    // and with it the keyboard that took the room.
    val shown = room >= 60.dp
    val height = if (shown) room else 0.dp
    // Both layers share one canvas, 360 wide, with the edge of the field at 298 and the hands from 280 to 330.
    val unit = height / 298f
    var greeted by rememberSaveable { mutableStateOf(false) }
    val rise = remember { Animatable(if (greeted) 0f else 1f) }
    val grip = remember { Animatable(if (greeted) 1f else 0f) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(Unit) {
        greeted = true
        launch { delay(230); grip.animateTo(1f, spring(dampingRatio = .5f, stiffness = 420f)) }
        rise.animateTo(0f, spring(dampingRatio = .62f, stiffness = 210f))
    }
    Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.TopCenter) {
        if (shown) Box(Modifier.size(unit * 360f, height).clipToBounds().semantics { heading(); contentDescription = "Kotolia" }
            .clickable(remember { MutableInteractionSource() }, null) {
                scope.launch {
                    rise.animateTo(.14f, spring(.9f, 900f))
                    rise.animateTo(0f, spring(.4f, 320f))
                }
            }) {
            Image(painterResource(R.drawable.mascot_peek), null, Modifier.fillMaxSize()
                .graphicsLayer { translationY = (rise.value * size.height).coerceAtLeast(0f) }, contentScale = ContentScale.FillBounds)
        }
        Box(Modifier.padding(top = height)) { field() }
        if (shown) Image(painterResource(R.drawable.mascot_hands), null, Modifier.padding(top = unit * 280f).size(unit * 360f, unit * 50f).graphicsLayer {
            alpha = (grip.value * 3f).coerceIn(0f, 1f)
            translationY = (grip.value - 1f) * 9.dp.toPx()
        }, contentScale = ContentScale.FillBounds)
    }
}

/** One row of sites. The rest stay with the bookmarks. */
@Composable
internal fun HomeLinks(store: LibraryStore) {
    var removing by remember { mutableStateOf<String?>(null) }
    removing?.let { id ->
        Confirm(stringResource(R.string.hide_shortcut), stringResource(R.string.keep_bookmark),
            stringResource(R.string.remove), { removing = null }) {
            store.tabs.hideShortcut(id, true)
            removing = null
        }
    }
    val bookmarks = remember(store.state, store.tabs.hidden) {
        store.state.list("bookmarks").filterNot { it.s("id") in store.tabs.hidden }.take(4)
    }
    if (bookmarks.isNotEmpty()) Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 26.dp)) {
        bookmarks.forEach { Shortcut(it, Modifier.weight(1f), { store.tabs.open(it.s("url")) }) { removing = it.s("id") } }
        repeat(4 - bookmarks.size) { Spacer(Modifier.weight(1f)) }
    }
}

@Composable
private fun Shortcut(row: RowData, modifier: Modifier, open: () -> Unit, hold: () -> Unit) {
    val press = remember { MutableInteractionSource() }
    val name = row.s("title").ifBlank { Uri.parse(row.s("url")).host.orEmpty() }
    Column(modifier.pressScale(press, .92f).combinedClickable(press, null, onClick = open,
        onLongClickLabel = stringResource(R.string.hide_shortcut), onLongClick = hold).padding(vertical = 6.dp, horizontal = 4.dp),
        horizontalAlignment = Alignment.CenterHorizontally) {
        SiteTile(row.s("url"), name, 54.dp)
        Text(name, Modifier.padding(top = 7.dp), maxLines = 1, overflow = TextOverflow.Ellipsis, textAlign = TextAlign.Center,
            style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}
