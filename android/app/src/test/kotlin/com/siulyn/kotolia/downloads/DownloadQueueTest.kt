package com.siulyn.kotolia.downloads

import com.siulyn.kotolia.core.MediaRecord
import com.siulyn.kotolia.MemorySettings
import com.siulyn.kotolia.core.obj
import kotlinx.coroutines.Job
import org.junit.Assert.*
import org.junit.Test

class DownloadQueueTest {
    private fun transfer(index: Int) =
        PlaybackDownload("https://example.org/$index.mp4", "Test", 0, "save-$index")

    @Test fun livePreviewOverridesFinitePageDurationOnlyForInlineCaptions() {
        val source = "https://example.org/event.m3u8"
        val preview = PlaybackDownload(source, "Test", 0, "event").apply { endpoint = "local-preview" }
        val page = obj("duration" to 30000, "webCaptionSource" to source, "waitingForCache" to preview.token)
        assertFalse(MediaRecord(page).withPreview(preview.endpoint, preview.live).row.optBoolean("webLive"))
        preview.markLive()
        val ready = MediaRecord(page).withPreview(preview.endpoint, preview.live).row
        assertTrue(ready.getBoolean("webLive"))
        assertEquals(preview.endpoint, ready.getString("preview"))
        assertFalse(ready.has("waitingForCache"))
        assertTrue(page.has("waitingForCache"))
        assertFalse(MediaRecord(obj("url" to source)).withPreview(preview.endpoint, preview.live).row.has("webLive"))
    }

    @Test fun changesInCapacitySkipCancelledJobsAndKeepAdmittedOnes() {
        val queue = DownloadQueue()
        val items = List(5, ::transfer)
        for (item in items) {
            item.enqueue()
            queue.add(item)
        }
        items[2].worker = Job().apply { cancel() }
        queue.admit(2)
        assertEquals(listOf(false, false, true, true, true), items.map { it.queued })
        queue.admit(1)
        assertFalse(queue.hasRoom(1))
        items[0].beginFinalization()
        assertFalse(queue.hasRoom(2))
        items[0].complete()
        assertTrue(items[0].finalizing)
        queue.admit(2)
        assertTrue(items[3].admission.isCompleted)
        assertFalse(items[4].admission.isCompleted)
        assertFalse(items[2].admission.isCompleted)
        queue.admit(3)
        assertTrue(items[4].admission.isCompleted)
        assertFalse(items[2].admission.isCompleted)
        assertFalse(queue.hasRoom(3))
    }

    @Test fun lookupUsesSourceMediaOrCheckpointAndRemovalIsIdempotent() {
        val queue = DownloadQueue()
        val item = transfer(0)
        queue.add(item)
        assertNull(queue.matching(null, ""))
        assertSame(item, queue.matching(item.source, ""))
        assertSame(item, queue.matching(null, "", item.key))
        item.mediaId = "original"
        assertSame(item, queue.matching("https://example.org/other.mp4", "original"))
        assertTrue(queue.remove(item))
        assertFalse(queue.remove(item))
        assertTrue(queue.transfers.isEmpty())
    }

    @Test fun closingPlaybackCancelsOnlyTheDisposablePreview() {
        val downloads = DownloadManager(MemorySettings().prefs)
        fun preview(key: String) = PlaybackDownload("https://example.org/$key.mp4", key, 0, key).apply {
            preparePreview()
            worker = Job()
        }
        val saved = preview("saved")
        downloads.preview = saved
        downloads.promote(saved)
        downloads.discardPreview()
        assertTrue(saved.onDemand && saved.promoted)
        assertFalse(saved.streaming)
        assertFalse(saved.worker!!.isCancelled)
        val temporary = preview("temporary")
        downloads.preview = temporary
        downloads.discardPreview()
        assertTrue(temporary.worker!!.isCancelled)
        assertNull(downloads.preview)
        assertEquals(listOf(saved), downloads.queue.transfers)
        saved.worker!!.cancel()
    }

    @Test fun reopeningRestoresAllThreeLimitsWithoutWritingDefaults() {
        val settings = MemorySettings()
        val manager = DownloadManager(settings.prefs)
        try {
            manager.changeVideoLimit(2)
            manager.changeSegmentLimit(12)
            manager.changeRequestLimit(24)
            val restored = DownloadManager(settings.prefs)
            assertEquals(2, restored.videoLimit)
            assertEquals(12, restored.segmentLimit)
            assertEquals(24, restored.requestLimit)
            assertEquals(3, settings.writes)
        } finally {
            VideoRequests.shared.resize(VideoRequests.DEFAULT)
        }
    }

    @Test fun downloadLimitsClampLegacyValuesWithoutResettingOtherOptions() {
        val settings = MemorySettings()
        settings.data["videoLimit"] = 20
        settings.data["segmentLimit"] = 0
        settings.data["globalRequestLimit"] = 30
        val downloads = DownloadManager(settings.prefs)
        assertEquals(6, downloads.videoLimit)
        assertEquals(1, downloads.segmentLimit)
        assertEquals(VideoRequests.DEFAULT, downloads.requestLimit)
        downloads.changeSegmentLimit(12)
        downloads.changeVideoLimit(2)
        assertEquals(12, settings.data["segmentLimit"])
        assertEquals(2, settings.data["videoLimit"])
        assertEquals(30, settings.data["globalRequestLimit"])
    }
}
