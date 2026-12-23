package com.siulyn.kotolia.library

import android.graphics.Bitmap
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.s
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

/** Gets a source ready before it is shown. A slow server only holds the page back for a moment. */
internal suspend fun prepareScope(store: LibraryStore, scope: String) {
    val shelf = store.remote.shelves.find { it.server.scope == scope } ?: return
    withTimeoutOrNull(600) {
        val server = shelf.server
        val root = store.remote.folders(server).root
        coroutineScope {
            launch { root.open() }
            stageTitles(server, shelf.items, shelf.framed, store.media).take(2).forEach { launch { warmCover(store, it) } }
            shelf.libraries.take(3).forEach { launch { it.peek() } }
            shelf.libraries.firstOrNull()?.let { first ->
                launch {
                    first.open()
                    first.titles.orEmpty().take(4).forEach { launch { warmPoster(server, it) } }
                }
            }
        }
        if (shelf.libraries.isEmpty()) coroutineScope { root.rows.take(6).forEach { launch { warmPoster(server, it) } } }
    }
}

private suspend fun warmPoster(server: MediaServer, item: RowData): Bitmap? {
    val id = item.s("Poster").ifEmpty { return null }
    return try { RemoteMedia.poster(server, id) }
    catch (e: CancellationException) { throw e }
    catch (_: Exception) { null }
}
