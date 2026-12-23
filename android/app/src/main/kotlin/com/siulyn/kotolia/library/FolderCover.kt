package com.siulyn.kotolia.library

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.interaction.InteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.GenericShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Movie
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s

private const val tabTop = .5f
private const val lipTop = .6f

/** The front of the folder: a tab on the left that eases down to a straight lip. */
private val pocket = GenericShape { size, _ ->
    val tab = size.height * tabTop
    val lip = size.height * lipTop
    val bend = size.width * .1f
    val round = size.height * .08f
    moveTo(0f, tab + round)
    quadraticTo(0f, tab, round, tab)
    lineTo(size.width * .36f, tab)
    cubicTo(size.width * .36f + bend * .6f, tab, size.width * .36f + bend * .4f, lip, size.width * .36f + bend, lip)
    lineTo(size.width - round, lip)
    quadraticTo(size.width, lip, size.width, lip + round)
    lineTo(size.width, size.height)
    lineTo(0f, size.height)
    close()
}

/**
 * A folder shows what is in it: up to three of its films stand in a pocket and rise when it is touched.
 * The contents are read once per visit, so opening the folder afterwards needs no waiting.
 */
@Composable
internal fun FolderCover(store: LibraryStore, server: MediaServer, item: RowData, touch: InteractionSource, modifier: Modifier = Modifier) {
    val folder = store.remote.folders(server)
    val id = item.s("ID")
    LaunchedEffect(folder, id) { folder.peek(id) }
    val inside = folder.peeks[id]
    val rows = remember(inside) { inside?.list("items").orEmpty() }
    val films = rows.filterNot { it.optBoolean("Folder") }
    val cards = (films + rows.filter { it.optBoolean("Folder") }).take(3)
    val inks = titleInks(item.s("Title"))
    val pressed by touch.collectIsPressedAsState()
    val lift by animateFloatAsState(if (pressed) 1f else 0f, spring(.6f, 380f), label = "Rise")
    val fan by animateFloatAsState(if (cards.isEmpty()) 0f else 1f, spring(.7f, 220f), label = "Fan")
    BoxWithConstraints(modifier.fillMaxSize().clip(RoundedCornerShape(14.dp))
        .background(Brush.linearGradient(listOf(lerp(inks[0], Color.Black, .38f), lerp(inks[1], Color.Black, .3f))))) {
        val card = maxWidth * .46f
        // The middle card stands in front, so it is drawn last.
        for (slot in listOf(1, 2, 0)) {
            val child = cards.getOrNull(slot) ?: continue
            val side = when (slot) { 1 -> -1; 2 -> 1; else -> 0 }
            Box(Modifier.align(Alignment.TopCenter).width(card).aspectRatio(1.5f).graphicsLayer {
                val open = fan * (1f + lift * .28f)
                translationX = side * size.width * .5f * open
                translationY = this@BoxWithConstraints.constraints.maxHeight *
                    (.44f - .3f * fan + (if (side == 0) 0f else .07f) - lift * .06f)
                rotationZ = side * 8f * open
                alpha = fan
            }.shadow(6.dp, RoundedCornerShape(8.dp)).clip(RoundedCornerShape(8.dp))) { MiniCover(store, server, child) }
        }
        Box(Modifier.fillMaxSize().drawWithContent {
            val shape = pocket.createOutline(size, layoutDirection, this)
            drawOutline(shape, Brush.verticalGradient(tabTop to lerp(inks[0], Color.White, .1f), 1f to lerp(inks[0], inks[1], .55f)))
            drawOutline(shape, Brush.verticalGradient(tabTop to Color.White.copy(.42f), .8f to Color.Transparent), style = Stroke(1.dp.toPx()))
            drawContent()
        })
        if (films.isNotEmpty()) Row(Modifier.align(Alignment.BottomStart).padding(start = 12.dp, bottom = 9.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
            Icon(Icons.Rounded.Movie, null, Modifier.size(15.dp), tint = Color.White.copy(.82f))
            Text(films.size.toString() + if (inside?.optBoolean("more") == true) "+" else "", color = Color.White.copy(.9f),
                style = MaterialTheme.typography.labelLarge)
        }
    }
}

/** A film already opened shows its own picture. Others use the server's poster or a printed cover. */
@Composable
internal fun MiniCover(store: LibraryStore, server: MediaServer, item: RowData) {
    val source = item.s("Source")
    val known = if (source.isEmpty()) null else store.media.find { it.s("url") == source }
    val poster = rememberPoster(server, item.s("Poster"))
    // A film that was never opened is described just well enough to find its frame.
    val film = known ?: remember(source) { RowData().put("id", source).put("url", source).put("kind", "online_stream") }
    val image = poster ?: if (source.isEmpty()) null else rememberCover(store, film)
    Artwork(image) { TitleCover(item.s("Title"), folder = item.optBoolean("Folder")) }
}
