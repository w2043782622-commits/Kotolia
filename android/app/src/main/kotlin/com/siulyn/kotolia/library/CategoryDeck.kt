package com.siulyn.kotolia.library

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.staggeredgrid.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.shared.*

/** From this many libraries on, a server opens with an index of them instead of one row after another. */
internal const val manyLibraries = 5

/** A library shown by one of its own scenes, with its name set over it like a title card. */
@Composable
internal fun CategoryTile(store: LibraryStore, server: MediaServer, library: RemoteLibrary, modifier: Modifier, large: Boolean = false, open: () -> Unit) {
    LaunchedEffect(library) { library.peek() }
    val press = remember { MutableInteractionSource() }
    val face = library.face
    val picture = remember(face) { face?.let { standIn(server, it).put("poster", it.widePicture) } }
    val shade = if (picture == null) null else rememberAmbient(store, picture).shade
    Box(modifier.pressScale(press).clip(RoundedCornerShape(18.dp)).clickable(press, null, onClick = open)) {
        if (picture != null) VideoCover(store, picture, Modifier.matchParentSize(), featured = true)
        else Box(Modifier.matchParentSize().background(Brush.linearGradient(titleInks(library.folder.s("Title")))))
        Box(Modifier.matchParentSize().background(Brush.verticalGradient(.2f to Color.Transparent, 1f to (shade ?: Color.Black).copy(.86f))))
        Row(Modifier.align(Alignment.BottomStart).fillMaxWidth().padding(horizontal = 14.dp, vertical = 11.dp), verticalAlignment = Alignment.Bottom) {
            Text(library.folder.s("Title"), Modifier.weight(1f), color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis,
                style = if (large) MaterialTheme.typography.headlineMedium else MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Black)
            if (library.total > 0) Text(library.total.toString(), color = Color.White.copy(.8f), style = MaterialTheme.typography.labelLarge)
        }
    }
}

/** The index of a server with many libraries. Tiles read one title each, and only once they are seen. */
@Composable
internal fun CategoryDeck(store: LibraryStore, shelf: RemoteShelf, all: () -> Unit, open: (RemoteLibrary) -> Unit) {
    Column(Modifier.padding(bottom = 18.dp)) {
        SectionHeader(stringResource(R.string.server_categories), action = all)
        LazyRow(contentPadding = PaddingValues(horizontal = 20.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            items(shelf.libraries, key = { it.folder.s("ID") }) { library ->
                CategoryTile(store, shelf.server, library, Modifier.size(196.dp, 122.dp)) { open(library) }
            }
        }
    }
}

/** Every library of a server hung on one wall, tall beside low, with a wide one here and there. */
@Composable
internal fun CategoryGallery(store: LibraryStore, shelf: RemoteShelf, close: () -> Unit, open: (RemoteLibrary) -> Unit) {
    BoxWithConstraints(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background)) {
        val edges = pageEdges()
        val lanes = ((maxWidth - edges.width) / 190.dp).toInt().coerceIn(2, 5)
        val status = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
        val gap = 12.dp
        val drop = 56.dp
        val lane = (maxWidth - edges.width - 40.dp - gap * (lanes - 1)) / lanes
        val tiles = remember(shelf.libraries, lane) {
            categoryWall(shelf.libraries.map { it.folder.s("ID") }, lanes, lane.value, gap.value, drop.value)
        }
        LazyVerticalStaggeredGrid(StaggeredGridCells.Fixed(lanes), Modifier.fillMaxSize(), state = shelf.categories,
            contentPadding = PaddingValues(start = edges.start + 20.dp, end = edges.end + 20.dp, top = status + 64.dp, bottom = LocalDockInset.current + 20.dp),
            horizontalArrangement = Arrangement.spacedBy(gap), verticalItemSpacing = gap) {
            shelf.libraries.forEachIndexed { index, library ->
                // Each tile goes to the shortest lane, so a gap here is what sets the next lane lower.
                if (index in 1 until lanes && index % 2 == 1) item("gap-$index") { Spacer(Modifier.height(drop - gap)) }
                val tile = tiles[index]
                item(library.folder.s("ID"), span = if (tile.wide) StaggeredGridItemSpan.FullLine else StaggeredGridItemSpan.SingleLane) {
                    CategoryTile(store, shelf.server, library, Modifier.fillMaxWidth().height(tile.height.dp), tile.wide || tile.height > lane.value * 1.1f) { open(library) }
                }
            }
        }
        Row(Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.background).padding(top = status).within(edges).padding(horizontal = 6.dp, vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically) {
            IconButton(close) { Icon(Icons.AutoMirrored.Rounded.ArrowBack, stringResource(R.string.back)) }
            Text(stringResource(R.string.server_categories), Modifier.semantics { heading() }, style = MaterialTheme.typography.titleLarge)
        }
    }
}
