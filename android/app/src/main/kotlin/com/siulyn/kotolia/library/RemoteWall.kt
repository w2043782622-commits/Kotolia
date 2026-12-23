package com.siulyn.kotolia.library

import androidx.compose.runtime.*
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/** One library of a media server. Its titles are read when its row first comes into view. */
internal class RemoteLibrary(private val server: MediaServer, val folder: RowData) {
    private val reading = Mutex()
    private var next = 0
    private var more = true
    var titles by mutableStateOf<List<RowData>?>(null)
        private set
    var failure by mutableIntStateOf(0)
        private set
    /** The title that stands for the whole library. */
    var face by mutableStateOf<RowData?>(null)
        private set
    var total by mutableIntStateOf(0)
        private set
    /** Titles read so far that the wall has not shown yet. */
    val waiting = ArrayDeque<RowData>()
    val ended get() = !more && waiting.isEmpty()

    /** Enough for a tile in the index: a few titles instead of a whole page. */
    suspend fun peek() {
        if (face != null || titles != null) return
        try { show(RemoteMedia.list(server, folder.s("ID"), limit = 6)) }
        catch (e: CancellationException) { throw e }
        catch (_: Exception) { /* The library reports the problem itself when it is opened. */ }
    }

    private fun show(page: RowData) {
        val rows = page.list("items")
        face = rows.firstOrNull { it.s("Backdrop").isNotEmpty() } ?: rows.firstOrNull { it.s("Poster").isNotEmpty() }
        total = page.optInt("total")
    }

    suspend fun open() { if (titles == null) read(first = true) }
    suspend fun refill(count: Int) { if (more && waiting.size < count) read(first = false) }

    private suspend fun read(first: Boolean) = reading.withLock {
        if (first && titles != null) return@withLock
        failure = 0
        try {
            val page = RemoteMedia.list(server, folder.s("ID"), next)
            val rows = page.list("items").filter { it.s("Poster").isNotEmpty() || it.s("Source").isNotEmpty() || it.optBoolean("Folder") }
            next = page.optInt("next")
            more = page.optBoolean("more")
            waiting += rows
            if (titles == null) titles = rows
            if (first) show(page)
        } catch (e: CancellationException) { throw e }
        catch (e: Exception) {
            failure = serverError(e)
            if (!first) throw e
        }
    }
}

/** Titles taken in turn from each queue, so films and shows are mixed instead of following one another. */
internal fun <T> takeInTurn(queues: List<ArrayDeque<T>>, count: Int): List<T> = buildList {
    while (size < count) {
        val before = size
        for (queue in queues) if (size < count) queue.removeFirstOrNull()?.let(::add)
        if (size == before) break
    }
}

/** Every title on a media server in one endless wall. Pages are read shortly before they scroll into view. */
internal class RemoteWall(private val libraries: List<RemoteLibrary>) {
    private val seen = mutableSetOf<String>()
    var rows by mutableStateOf(emptyList<RowData>())
        private set
    var ended by mutableStateOf(false)
        private set
    var failure by mutableIntStateOf(0)
        private set
    private var busy = false

    /** A small collection is already in full view in its rows, so the wall would only repeat it. */
    fun worthwhile(perRow: Int) = libraries.any { library -> library.titles?.let { it.size > perRow } ?: (library.failure == 0) }

    suspend fun more() {
        if (busy || ended) return
        busy = true
        failure = 0
        try {
            val count = rows.size
            // A page can hold only titles already on the wall, so go on until something new appears.
            while (rows.size == count && !ended) {
                // A few libraries at a time. The next one joins when one of them runs out.
                val current = libraries.filterNot { it.ended }.take(4)
                current.forEach { it.refill(step) }
                rows = rows + takeInTurn(current.map { it.waiting }, step).filter { seen.add(it.s("ID") + it.s("Source")) }
                ended = libraries.all { it.ended }
            }
        } catch (e: CancellationException) { throw e }
        catch (e: Exception) { failure = serverError(e) }
        finally { busy = false }
    }

    private companion object { const val step = 30 }
}
