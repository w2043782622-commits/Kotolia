package com.siulyn.kotolia.browser

import com.siulyn.kotolia.core.obj
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class InlineVideoActionTest {
    private val source = "https://example.org/video.mp4"

    private fun action(name: String, live: Int = 0, duration: Long = 5000L,
                       ticket: String = "page", video: String = source): InlineVideoAction? {
        val intent = obj("name" to name, "ticket" to ticket, "source" to video,
            "time" to 1200L, "cover" to "image")
        val result = obj("inlineIntent" to intent, "videoKey" to "key", "time" to 1500L,
            "liveStream" to live, "duration" to duration)
        return InlineVideoAction.decode(result, "page", source)
    }

    @Test fun rejectsUnrelatedOrUnknownActions() {
        assertNull(action("save", ticket = "previous"))
        assertNull(action("stop", video = "other"))
        assertNull(action("unknown"))
        assertNull(InlineVideoAction.decode(obj(), "page", source))
    }

    @Test fun liveVideoCanControlCaptionsButCannotBeSavedOrDownloaded() {
        assertEquals(InlineVideoAction.Generate, action("generate", live = 1))
        assertEquals(InlineVideoAction.Stop, action("stop", live = 1))
        assertNull(action("save", live = 1))
        assertNull(action("download", live = 1))
    }

    @Test fun onlySavingRequiresDurationAndKeepsBothTimes() {
        assertNull(action("save", duration = 0))
        assertEquals(InlineVideoAction.Download, action("download", duration = 0))
        assertEquals(InlineVideoAction.Save("key", 5000, 1500, "image", 1200), action("save"))
    }
}
