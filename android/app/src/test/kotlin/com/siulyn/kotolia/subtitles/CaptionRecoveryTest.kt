package com.siulyn.kotolia.subtitles

import com.siulyn.kotolia.core.SubtitleCue
import com.siulyn.kotolia.core.obj
import java.io.IOException
import java.util.concurrent.CancellationException
import kotlinx.coroutines.runBlocking
import org.json.JSONArray
import org.junit.Assert.*
import org.junit.Test

class CaptionRecoveryTest {
    @Test fun cachedReaderSkipsProducerEvenWhenStatusReturnsTheSameToken() = runBlocking {
        var done = false
        var requests = 0
        val open = awaitCaptionStream("current", { done }, { false }, status = {
            requests++
            done = true
            "current"
        }, sleep = { fail("Cache hit must not wait for a producer") })
        assertFalse(open)
        assertEquals(1, requests)
        assertFalse(awaitCaptionStream("current", { true }, { false }, status = { error("Already done") }))
    }

    @Test fun onlyTheCurrentSessionOpensAndSeekCancelsAnOutstandingPoll() = runBlocking {
        var waits = 0
        assertTrue(awaitCaptionStream("current", { false }, { false },
            status = { if (waits == 0) "old" else "current" }, sleep = { waits++ }))
        assertEquals(1, waits)
        var interrupted = false
        try {
            awaitCaptionStream("current", { false }, { interrupted }, status = {
                interrupted = true
                "current"
            })
            fail("The seek should cancel the producer")
        } catch (_: CancellationException) { }
    }

    @Test fun networkBackoffHasAnUpperBoundAndStopWins() = runBlocking {
        val slept = mutableListOf<Long>()
        val value = retryCaption(changed = { false }, sleep = { slept.add(it) }) { attempt ->
            if (attempt < 2) throw IOException()
            12
        }
        assertEquals(12, value)
        assertEquals(listOf(350L, 700L), slept)
        var attempts = 0
        var interrupted = false
        try {
            retryCaption(changed = { true }, interrupted = { interrupted }, sleep = { interrupted = true }) {
                attempts++
                throw IOException()
            }
        } catch (_: CancellationException) { /* Expected after the first wait. */ }
        assertEquals(1, attempts)
        attempts = 0
        try {
            retryCaption(changed = { false }, sleep = {}) {
                attempts++
                throw IOException()
            }
        } catch (_: IOException) { /* Retry budget reached. */ }
        assertEquals(3, attempts)
    }

    @Test fun reconnectRequiresTheSameByteRangeAndEveryInterval() {
        val window = obj("anchor" to 0, "end" to 30)
        fun plan(length: Int = 16, next: Int = 30, end: Int = 60) = CaptionPlan.decode(obj(
            "length" to length, "windows" to JSONArray(listOf(window, obj("anchor" to next, "end" to end)))))
        val original = requireNotNull(plan())
        assertTrue(original.matches(requireNotNull(plan())))
        assertFalse(original.matches(requireNotNull(plan(length = 17))))
        assertFalse(original.matches(requireNotNull(plan(next = 31))))
        assertFalse(original.matches(requireNotNull(plan(end = 61))))
        assertNull(plan(next = 29))
        assertEquals(setOf(0L), original.recognized(listOf(window, obj("anchor" to 30, "end" to 58))))
        val seen = original.coverage(setOf(0L))
        assertEquals(30L, seen.completedMs)
        assertEquals(55L, seen.heardMs(listOf(obj("start" to 35, "end" to 55), obj("start" to 12, "end" to 29)).map(::SubtitleCue)))
    }

    @Test fun repeatedSeekInvalidatesOnlyTheCurrentReader() {
        val plan = requireNotNull(CaptionPlan.decode(obj("windows" to JSONArray(listOf(obj("anchor" to 10, "end" to 20))))))
        var published = 0
        val old = WindowAttempt(plan.windows.single()) { published++ }
        assertFalse(old.interrupt(19))
        assertTrue(old.interrupt(20))
        assertFalse(old.interrupt(30))
        val next = WindowAttempt(plan.windows.single()) { published++ }
        assertNotEquals(old.token, next.token)
        old.confirm(20)
        next.confirm(10)
        assertEquals(0, published)
        next.confirm(20)
        next.confirm(20)
        assertEquals(1, published)
    }
}
