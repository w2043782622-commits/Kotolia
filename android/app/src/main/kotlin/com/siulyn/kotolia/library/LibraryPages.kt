package com.siulyn.kotolia.library

import android.os.SystemClock
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

/** A page above the library's front page. */
internal sealed interface LibraryPage {
    data class Series(val id: String) : LibraryPage
    data class Show(val show: RemoteShow) : LibraryPage
    data class Categories(val shelf: RemoteShelf) : LibraryPage
    data class Folder(val level: FolderLevel) : LibraryPage

    fun leadsTo(other: LibraryPage) = when {
        this is Folder && other is Folder -> level.server.id == other.level.server.id && level.id == other.level.id
        else -> this == other
    }
}

/**
 * The way from the front page to where one is now. Every deeper page is one step on it, so going back
 * always retraces the way in, and a film played on the way returns to the page it was started from.
 */
internal class LibraryPages(private val clock: () -> Long = SystemClock::uptimeMillis) {
    var stack by mutableStateOf(emptyList<LibraryPage>())
        private set
    private var moved = Long.MIN_VALUE / 2

    fun open(page: LibraryPage) {
        // A second tap lands on the page that is already leaving.
        if (stack.lastOrNull()?.leadsTo(page) == true || clock() - moved < 320) return
        moved = clock()
        stack = stack + page
    }

    fun back() { stack = stack.dropLast(1) }
    fun home() { stack = emptyList() }
    /** Keep the way up to and including this page. */
    fun backTo(page: LibraryPage) { stack = stack.take(stack.indexOf(page) + 1) }
    fun remove(lost: (LibraryPage) -> Boolean) { if (stack.any(lost)) stack = stack.takeWhile { !lost(it) } }
}
