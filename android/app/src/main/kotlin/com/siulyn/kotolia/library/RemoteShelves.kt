package com.siulyn.kotolia.library

import androidx.compose.runtime.*
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s
import kotlinx.coroutines.*

private const val serverPrefix = "server:"
internal const val deviceScope = "device"

internal val MediaServer.scope get() = serverPrefix + id
internal fun String.isServerScope() = startsWith(serverPrefix)
internal val RowData.serverId get() = s("url").takeIf { it.startsWith("nas://") }?.removePrefix("nas://")?.substringBefore('/')
internal val MediaServer.isCatalog get() = kind in setOf("jellyfin", "emby", "plex")

/** Titles from one server, ready to stand beside local films. */
internal class RemoteShelf(val server: MediaServer) {
    var items by mutableStateOf(emptyList<RowData>())
    /** The libraries of a media server, in the server's own order. */
    var libraries by mutableStateOf(emptyList<RemoteLibrary>())
    var wall by mutableStateOf<RemoteWall?>(null)
    /** Films on a share whose frames are ready, so the stage never opens on a blank picture. */
    var framed by mutableStateOf(emptyList<RowData>())
    /** Every frame was tried. Connecting another server interrupts the work, which then goes on where it stopped. */
    var developed = false
    var loading by mutableStateOf(true)
    var failure by mutableIntStateOf(0)
    /** Where the page of all libraries stood. */
    val categories = androidx.compose.foundation.lazy.staggeredgrid.LazyStaggeredGridState()
}

internal class RemoteShelves(private val store: LibraryStore) {
    var shelves by mutableStateOf(emptyList<RemoteShelf>())
        private set
    private var work: Job? = null
    private val folders = mutableMapOf<String, RemoteFolders>()

    /** Browsing keeps its place while a film plays or another tab is open. */
    fun folders(server: MediaServer) = folders.getOrPut(server.payload().toString()) { RemoteFolders(server) }

    private val shows = mutableMapOf<String, RemoteShow>()
    fun show(server: MediaServer, row: RowData) = shows.getOrPut(server.id + row.s("ID")) { RemoteShow(store, server, row) }

    fun named(id: String?) = shelves.find { it.server.id == id }?.server

    /** Keep shelves that already have titles. A changed account or an explicit retry reads the server again. */
    fun refresh(retry: String? = null) {
        val previous = work
        work = store.launch {
            previous?.cancelAndJoin()
            val servers = MediaAccounts(store).all()
            shelves = servers.map { server ->
                shelves.find { it.server.id == server.id && it.server.payload().toString() == server.payload().toString() }
                    ?: RemoteShelf(server)
            }
            supervisorScope {
                for (shelf in shelves) {
                    if (shelf.items.isEmpty() || shelf.server.id == retry) launch { load(shelf) }
                    else if (!shelf.server.isCatalog && !shelf.developed) launch { frame(shelf) }
                }
            }
        }
    }

    private suspend fun load(shelf: RemoteShelf) {
        shelf.loading = true
        shelf.failure = 0
        try {
            val root = RemoteMedia.list(shelf.server).list("items")
            if (!shelf.server.isCatalog) shelf.items = root.take(18) // Folders come first and show their own contents.
            else {
                val libraries = root.filter { it.optBoolean("Folder") }.map { RemoteLibrary(shelf.server, it) }
                // Enough for the stage and the first screen. The other libraries are read when they scroll into view.
                val first = libraries.take(3)
                coroutineScope { first.forEach { launch { it.open() } } }
                first.firstOrNull { it.failure != 0 && first.all { row -> row.titles == null } }?.let { shelf.failure = it.failure }
                shelf.items = first.flatMap { it.titles.orEmpty().take(18) }.distinctBy { it.s("ID") + it.s("Source") }.take(18)
                shelf.wall = RemoteWall(libraries)
                shelf.libraries = libraries
            }
        } catch (e: CancellationException) { throw e }
        catch (e: Exception) { shelf.failure = serverError(e) }
        finally { shelf.loading = false }
        if (!shelf.server.isCatalog) frame(shelf)
    }

    private suspend fun frame(shelf: RemoteShelf) {
        val folder = folders(shelf.server)
        val films = shelf.items.filter { it.s("Source").isNotEmpty() }.toMutableList()
        for (child in shelf.items.filter { it.optBoolean("Folder") }.take(4)) {
            if (films.size >= 5) break
            folder.peek(child.s("ID"))
            films += folder.peeks[child.s("ID")]?.list("items").orEmpty().filter { it.s("Source").isNotEmpty() }.take(2)
        }
        val ready = mutableListOf<RowData>()
        for (film in films.take(5)) {
            val seen = try { RemoteStills.frame(store, shelf.server, film.s("Source"), large = false) != null }
                catch (e: CancellationException) { throw e }
                catch (_: Exception) { false }
            if (seen) ready += film
            // The first frame opens the stage and the others join it, unless a fuller set is already there.
            if (ready.size > shelf.framed.size) shelf.framed = ready.toList()
        }
        shelf.framed = ready
        shelf.developed = true
    }
}
