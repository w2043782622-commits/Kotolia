package com.siulyn.kotolia.library

import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.runtime.*
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.withPermit

/** What has been read from one server's folders, shared by covers and pages. */
internal class RemoteFolders(val server: MediaServer, private val read: suspend (id: String, start: Int) -> RowData = { id, start -> RemoteMedia.list(server, id, start) }) {
    /** First pages by folder. Covers show them and opening the folder starts from them. */
    val peeks = mutableStateMapOf<String, RowData>()
    private val peeking = Semaphore(2)
    val root = FolderLevel(this, emptyList())

    fun level(trail: List<RowData>) = FolderLevel(this, trail)

    suspend fun page(id: String, start: Int) = read(id, start)

    suspend fun peek(id: String) {
        if (id in peeks) return
        try { peeking.withPermit { if (id !in peeks) peeks[id] = read(id, 0) } }
        catch (e: CancellationException) { throw e }
        catch (_: Exception) { /* The folder itself reports the problem when it is opened. */ }
    }
}

/** One folder with its own titles and place. A deeper folder is another level, and this one stays as it was. */
internal class FolderLevel(private val folders: RemoteFolders, val trail: List<RowData>) {
    val server get() = folders.server
    val id = trail.lastOrNull()?.s("ID").orEmpty()
    val title = trail.lastOrNull()?.s("Title") ?: folders.server.name
    val grid = LazyGridState()
    var rows by mutableStateOf(emptyList<RowData>())
        private set
    var total by mutableIntStateOf(0)
        private set
    var more by mutableStateOf(false)
        private set
    var loading by mutableStateOf(true)
        private set
    var failure by mutableIntStateOf(0)
        private set
    var query by mutableStateOf("")
    val visible get() = rows.filter { it.s("Title").contains(query, true) }
    private var next = 0
    private var fresh = false
    // One request at a time, so a page that is being left can neither end nor overwrite the work of the next.
    private val turn = Mutex()

    private fun take(page: RowData, first: Boolean) {
        rows = (if (first) emptyList() else rows) + page.list("items")
        next = page.optInt("next")
        more = page.optBoolean("more")
        total = page.optInt("total")
    }

    // What the cover already showed is there from the first frame, so the page arrives complete.
    init { folders.peeks[id]?.let { take(it, first = true); loading = false } }

    /** Make sure that what the cover knew is still true. */
    suspend fun open() { if (!fresh) reload() }

    /** Titles stay in place until the new ones have arrived. */
    suspend fun reload() = read {
        val page = folders.page(id, 0)
        val same = rows.size >= page.list("items").size && page.list("items").map { it.toString() } == rows.take(page.list("items").size).map { it.toString() }
        if (!same || rows.isEmpty()) take(page, first = true)
        folders.peeks[id] = page
        fresh = true
    }

    suspend fun more() {
        val from = next
        read { if (more && from == next) take(folders.page(id, next), first = false) }
    }

    private suspend fun read(work: suspend () -> Unit) = turn.withLock {
        loading = true
        failure = 0
        try { work() }
        catch (e: CancellationException) { throw e }
        catch (e: Exception) { failure = serverError(e) }
        finally { loading = false }
    }
}
