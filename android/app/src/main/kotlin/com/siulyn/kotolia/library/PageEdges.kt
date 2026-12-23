package com.siulyn.kotolia.library

import androidx.compose.foundation.layout.*
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.constrainWidth
import androidx.compose.ui.unit.offset

/** What a camera cutout or a side navigation bar takes from a page that otherwise fills the screen. */
internal data class PageEdges(val start: Dp, val end: Dp) {
    val width: Dp get() = start + end
}

@Composable
internal fun pageEdges(): PageEdges {
    val room = WindowInsets.safeDrawing.only(WindowInsetsSides.Horizontal).asPaddingValues()
    val direction = LocalLayoutDirection.current
    return PageEdges(room.calculateStartPadding(direction), room.calculateEndPadding(direction))
}

internal fun Modifier.within(edges: PageEdges): Modifier = padding(start = edges.start, end = edges.end)

/** Reaches back over the padding of the list around it, so a picture still runs from edge to edge. */
internal fun Modifier.bleed(edges: PageEdges): Modifier = layout { measurable, constraints ->
    val extra = edges.width.roundToPx()
    val placeable = measurable.measure(constraints.offset(horizontal = extra))
    layout(constraints.constrainWidth(placeable.width - extra), placeable.height) { placeable.placeRelative(-edges.start.roundToPx(), 0) }
}
