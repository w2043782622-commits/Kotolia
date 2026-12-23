package com.siulyn.kotolia.library

import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.obj
import com.siulyn.kotolia.core.s
import kotlinx.coroutines.*
import org.json.JSONArray
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test

class LibraryPagesTest {
    private val server = MediaServer("id", "webdav", "Share", "http://127.0.0.1")
    private fun folder(id: String) = obj("ID" to id, "Title" to id, "Folder" to true)
    private fun page(vararg titles: String, next: Int = 0) =
        obj("items" to JSONArray(titles.map { obj("ID" to it, "Title" to it) }), "next" to next, "more" to (next > 0))

    @Test fun hurriedTapsOpenOnePage() {
        var now = 1000L
        val pages = LibraryPages { now }
        val folders = RemoteFolders(server) { _, _ -> page() }
        fun open(vararg trail: String) = pages.open(LibraryPage.Folder(folders.level(trail.map(::folder))))
        open("a")
        open("a")
        now += 100
        open("b")
        assertEquals(1, pages.stack.size)
        now += 1000
        open("a")
        assertEquals(1, pages.stack.size)
        open("a", "b")
        assertEquals(2, pages.stack.size)
        pages.back()
        assertEquals("a", (pages.stack.single() as LibraryPage.Folder).level.id)
    }

    @Test fun leavingAFolderWhileItLoadsDoesNotDisturbAnother() = runBlocking {
        val gate = CompletableDeferred<Unit>()
        val folders = RemoteFolders(server) { id, _ -> if (id == "slow") gate.await(); page(id + "1", id + "2") }
        val slow = folders.level(listOf(folder("slow")))
        val quick = folders.level(listOf(folder("quick")))
        val leaving = launch { slow.open() }
        yield()
        quick.open()
        leaving.cancelAndJoin()
        assertEquals(listOf("quick1", "quick2"), quick.rows.map { it.s("ID") })
        assertFalse(quick.loading)
        gate.complete(Unit)
        slow.open()
        assertEquals(listOf("slow1", "slow2"), slow.rows.map { it.s("ID") })
    }

    @Test fun pagesFollowEachOtherOnce() = runBlocking {
        val folders = RemoteFolders(server) { _, start -> if (start == 0) page("a", "b", next = 2) else page("c") }
        val level = folders.level(listOf(folder("films")))
        level.open()
        listOf(launch { level.more() }, launch { level.more() }).joinAll()
        assertEquals(listOf("a", "b", "c"), level.rows.map { it.s("ID") })
        assertFalse(level.more)
    }
}
