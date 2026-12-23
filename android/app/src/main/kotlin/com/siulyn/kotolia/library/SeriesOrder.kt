package com.siulyn.kotolia.library

import com.siulyn.kotolia.core.LibraryAccess
import com.siulyn.kotolia.core.CoreCommand
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.scrollBy
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.DragHandle
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import com.siulyn.kotolia.R
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.s

internal fun List<String>.moveEpisode(id: String, target: Int): List<String> {
    val index = indexOf(id)
    if (index < 0 || target !in indices || target == index) return this
    return toMutableList().apply { add(target, removeAt(index)) }
}

@Composable
internal fun ReorderEpisodes(store: LibraryAccess, id: String, episodes: List<RowData>, close: () -> Unit) {
    val byId = remember(episodes) { episodes.associateBy { it.s("id") } }
    val original = remember(episodes) { episodes.map { it.s("id") } }
    var order by remember(original) { mutableStateOf(original) }
    val list = rememberLazyListState()
    val height = 68.dp
    val pixels = with(LocalDensity.current) { height.roundToPx().toFloat() }
    var dragging by remember(original) { mutableStateOf<String?>(null) }
    var center by remember { mutableFloatStateOf(0f) }
    fun top(index: Int) = (index - list.firstVisibleItemIndex) * pixels - list.firstVisibleItemScrollOffset
    fun update(key: String) {
        val target = ((center - top(0)) / pixels).toInt().coerceIn(order.indices)
        order = order.moveEpisode(key, target)
    }
    // Keep the handle under the pointer while scrolling through a long season.
    LaunchedEffect(dragging, pixels) {
        val key = dragging ?: return@LaunchedEffect
        while (dragging == key) {
            withFrameNanos { }
            val end = list.layoutInfo.viewportEndOffset.toFloat()
            val delta = when {
                center < pixels * .65f -> center - pixels * .65f
                center > end - pixels * .65f -> center - end + pixels * .65f
                else -> 0f
            }
            if (delta != 0f && list.scrollBy(delta.coerceIn(-pixels / 10, pixels / 10)) != 0f) update(key)
        }
    }
    SeriesEditor(stringResource(R.string.series_reorder), order != original, close, {
        close()
        store.change(CoreCommand.Series.order(id, order))
    }) {
        Text(stringResource(R.string.series_order_hint), Modifier.padding(vertical = 10.dp),
            style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        val up = stringResource(R.string.move_up)
        val down = stringResource(R.string.move_down)
        LazyColumn(Modifier.weight(1f), state = list) {
            itemsIndexed(order, key = { _, key -> key }) { index, key ->
                val active = dragging == key
                Row(Modifier.fillMaxWidth().height(height)
                    .zIndex(if (active) 1f else 0f)
                    .graphicsLayer { translationY = if (active) center - top(index) - pixels / 2 else 0f }
                    .background(if (active) MaterialTheme.colorScheme.secondaryContainer else MaterialTheme.colorScheme.surface)
                    .padding(start = 12.dp)
                    .semantics(mergeDescendants = true) {
                        customActions = buildList {
                            if (index > 0) add(CustomAccessibilityAction(up) { order = order.moveEpisode(key, index - 1); true })
                            if (index < order.lastIndex) add(CustomAccessibilityAction(down) { order = order.moveEpisode(key, index + 1); true })
                        }
                    },
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text((index + 1).toString(), color = MaterialTheme.colorScheme.primary)
                    Text(byId.getValue(key).s("title"), Modifier.weight(1f), maxLines = 2, overflow = TextOverflow.Ellipsis)
                    Icon(Icons.Rounded.DragHandle, stringResource(R.string.series_reorder),
                        Modifier.size(52.dp).pointerInput(key, pixels) {
                            detectDragGestures(
                                onDragStart = {
                                    center = top(order.indexOf(key)) + pixels / 2
                                    dragging = key
                                },
                                onDragEnd = { dragging = null }, onDragCancel = { dragging = null },
                            ) { change, delta ->
                                change.consume()
                                center = (center + delta.y).coerceIn(0f, list.layoutInfo.viewportEndOffset.toFloat())
                                update(key)
                            }
                        }.padding(14.dp))
                }
            }
        }
    }
}
