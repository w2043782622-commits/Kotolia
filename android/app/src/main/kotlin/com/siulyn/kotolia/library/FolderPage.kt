package com.siulyn.kotolia.library

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.grid.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.shared.*
import kotlinx.coroutines.launch

/** A folder or a library opens like every other page of the library: under a scene of its own. */
@Composable
internal fun FolderPage(store: LibraryStore, level: FolderLevel, close: () -> Unit, up: (depth: Int) -> Unit, open: (RowData) -> Unit) {
    val scope = rememberCoroutineScope()
    LaunchedEffect(level) { level.open() }
    val lead = level.rows.firstOrNull { it.widePicture.isNotEmpty() || it.s("Source").isNotEmpty() }
    val picture = remember(lead?.s("ID"), lead?.s("Source")) { lead?.let { standIn(level.server, it).put("poster", it.widePicture) } }
    val ambient = if (picture == null) Ambient.Default else rememberAmbient(store, picture)
    val page by animateColorAsState(ambient.page(), tween(400), label = "Page")
    val shade by animateColorAsState(ambient.shade, tween(400), label = "Shade")
    val status = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    val edges = pageEdges()
    BoxWithConstraints(Modifier.fillMaxSize().background(page)) {
        val height = (maxHeight * .36f).coerceIn(220.dp, 400.dp)
        val grid = level.grid
        val barAt = with(LocalDensity.current) { (height - status - 84.dp).roundToPx() }
        val covered by remember(barAt) { derivedStateOf { grid.firstVisibleItemIndex == 0 && grid.firstVisibleItemScrollOffset < barAt } }
        val columns = remember(maxWidth, edges) { ShelfColumns(maxWidth - edges.width, false) }
        val whole: LazyGridItemSpanScope.() -> GridItemSpan = { GridItemSpan(maxLineSpan) }
        LazyVerticalGrid(GridCells.Fixed(columns.tracks), Modifier.fillMaxSize(), grid,
            contentPadding = PaddingValues(start = edges.start, end = edges.end, bottom = LocalDockInset.current + 16.dp)) {
            item("hero", span = whole) {
                Box(Modifier.bleed(edges).fillMaxWidth().height(height).clipToBounds()) {
                    val drift = Modifier.matchParentSize().graphicsLayer {
                        translationY = if (grid.firstVisibleItemIndex == 0) grid.firstVisibleItemScrollOffset * .4f else 0f
                    }
                    if (picture != null) VideoCover(store, picture, drift, featured = true)
                    else Box(drift.background(Brush.linearGradient(titleInks(level.title))))
                    Box(Modifier.matchParentSize().background(Brush.verticalGradient(0f to shade.copy(.5f), .3f to shade.copy(.04f), .88f to shade.copy(.94f))))
                    Column(Modifier.align(Alignment.BottomStart).within(edges).padding(bottom = 34.dp).graphicsLayer {
                        val gone = if (grid.firstVisibleItemIndex == 0) grid.firstVisibleItemScrollOffset / (height.toPx() * .62f) else 1f
                        alpha = (1f - gone).coerceIn(0f, 1f)
                    }) {
                        Trail(level, up)
                        Row(Modifier.fillMaxWidth().padding(horizontal = 20.dp), verticalAlignment = Alignment.Bottom) {
                            Text(level.title, Modifier.weight(1f).semantics { heading() }, color = Color.White, maxLines = 2,
                                overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.displaySmall, fontWeight = FontWeight.Black)
                            if (level.total > 0) Text(level.total.toString(), Modifier.padding(bottom = 6.dp), color = Color.White.copy(.8f),
                                style = MaterialTheme.typography.titleMedium)
                        }
                    }
                    Box(Modifier.align(Alignment.BottomCenter).fillMaxWidth().height(20.dp)
                        .background(page, RoundedCornerShape(topStart = 20.dp, topEnd = 20.dp)))
                }
            }
            folderTitles(store, level, columns.posters, columns.films) { open(it) }
        }
        StatusBarOnPicture(covered)
        PictureBar(level.title, "", covered, page, status, close) {
            IconButton({ scope.launch { level.reload() } }, enabled = !level.loading) {
                Icon(Icons.Rounded.Refresh, stringResource(R.string.nas_reload), tint = it)
            }
        }
    }
}

/** The bar of a page under a picture. It turns into a plain heading once the picture has scrolled away. */
@Composable
internal fun PictureBar(title: String, detail: String, covered: Boolean, page: Color, status: Dp, close: () -> Unit,
                        actions: @Composable (ink: Color) -> Unit = {}) {
    val solid by androidx.compose.animation.core.animateFloatAsState(if (covered) 0f else 1f, tween(Motion.Emphasis), label = "Bar")
    val ink by animateColorAsState(if (covered) Color.White else MaterialTheme.colorScheme.onBackground, tween(Motion.Emphasis), label = "Ink")
    Row(Modifier.fillMaxWidth().background(page.copy(solid)).padding(top = status).within(pageEdges()).padding(horizontal = 6.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically) {
        IconButton(close) { Icon(Icons.AutoMirrored.Rounded.ArrowBack, stringResource(R.string.back), tint = ink) }
        Box(Modifier.weight(1f)) {
            androidx.compose.animation.AnimatedVisibility(!covered, enter = fadeIn(), exit = fadeOut()) {
                Column {
                    Text(title, color = ink, maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.titleMedium)
                    if (detail.isNotEmpty()) Text(detail, color = ink.copy(.7f), maxLines = 1, overflow = TextOverflow.Ellipsis,
                        style = MaterialTheme.typography.bodySmall)
                }
            }
        }
        actions(ink)
    }
}

/** Where this folder sits. Each step leads back to it. */
@Composable
private fun Trail(level: FolderLevel, up: (Int) -> Unit) {
    Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 14.dp), verticalAlignment = Alignment.CenterVertically) {
        (listOf(level.server.name) + level.trail.dropLast(1).map { it.s("Title") }).forEachIndexed { depth, name ->
            Text(name, Modifier.clip(RoundedCornerShape(8.dp)).clickable { up(depth) }.padding(horizontal = 6.dp, vertical = 7.dp),
                color = Color.White.copy(.84f), style = MaterialTheme.typography.bodyMedium, maxLines = 1)
            Icon(Icons.Rounded.ChevronRight, null, Modifier.size(16.dp), tint = Color.White.copy(.6f))
        }
    }
}
