package com.siulyn.kotolia.core

import org.junit.Assert.assertEquals
import org.junit.Test

class CoreCommandTest {
    private fun check(command: CoreCommand, op: String, vararg args: Pair<String, Any>) {
        assertEquals(op, command.op)
        assertEquals(args.toMap(), command.args.toMap())
    }

    @Test fun commandsKeepTheWireContract() {
        check(CoreCommand.addPlayable("u", "t"), "add", "url" to "u", "title" to "t", "playOnly" to true)
        check(CoreCommand.addDownload("u", "t", "p", "s"), "add",
            "url" to "u", "title" to "t", "path" to "p", "preview" to true, "streamId" to "s")
        check(CoreCommand.cancelDownload("d", "u"), "task", "id" to "d", "url" to "u", "status" to "canceled")
        check(CoreCommand.History.position("m", 5, 0), "position", "id" to "m", "position" to 5L, "duration" to 0L)
        check(CoreCommand.History.keepPlayback(30), "historyPolicy", "days" to 30)
        check(CoreCommand.History.clearVisits, "clearHistory")
        check(CoreCommand.Bookmarks.toggle("u", "t"), "bookmark", "url" to "u", "title" to "t")
        check(CoreCommand.Bookmarks.createFolder("t", ""), "bookmarkFolder", "title" to "t", "parent" to "")
        check(CoreCommand.Bookmarks.renameFolder("f", "t"), "bookmarkFolder", "id" to "f", "title" to "t")
    }

    @Test fun seriesCommandsSendOnlyTheFieldsTheyChange() {
        check(CoreCommand.Series.rename("s", "t"), "series", "id" to "s", "title" to "t")
        check(CoreCommand.Series.move("s", ""), "series", "id" to "s", "folder" to "")
        check(CoreCommand.Series.cover("s", "m"), "series", "id" to "s", "coverId" to "m")
        check(CoreCommand.Series.detach("m"), "seriesDetach", "id" to "m")
    }
}
