package com.siulyn.kotolia.cloud

import com.siulyn.kotolia.core.SubtitleSnapshot
import com.siulyn.kotolia.core.obj
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.*
import org.json.JSONArray
import org.junit.Assert.*
import org.junit.Test

class CloudQueueTest {
    private fun cue(id: Long) = CloudCue(id, id * 100L, id * 100L + 100L, "source $id", "")
    private val sample = (1L..8L).map(::cue)

    @Test fun defaultsAndEndpointNormalizationAreStable() {
        val config = CloudProfile(revision = "a".repeat(64))
        assertEquals(listOf(4, 10, 2), listOf(config.concurrency, config.context, config.retries))
        assertFalse(config.thinking)
        assertEquals(config, CloudProfile.decode(config.encode()))
        assertEquals("https://example.test/v1/chat/completions", endpoint("https://example.test"))
        assertEquals("https://example.test/v1/chat/completions", endpoint("https://example.test/v1/"))
        assertEquals(FLASH_URL, endpoint(FLASH_URL))
        for (bad in listOf("http://example.test", "https://name@example.test", "https://example.test/?token=x",
            "https://example.test/v1/v1", "https://example.test/chat/completions/chat/completions",
            "https://example.test/a/../b", "https://example.test/path#fragment", "https://example.test:99000")) {
            assertThrows(CloudFailure::class.java) { endpoint(bad) }
        }
    }

    @Test fun credentialsAndConfigurationDoNotEchoSensitiveValues() {
        assertEquals("example.test", CloudProfile(name = "", address = "https://example.test", deepSeek = false)
            .normalized().name)
        assertFalse(Credential("private").toString().contains("private"))
        assertFalse(CloudProfile(prompt = "never print this").toString().contains("print"))
        assertThrows(CloudFailure::class.java) { Credential("a\nb") }
    }

    @Test fun rejectsExcessNestingBeforeParsingWhileIgnoringQuotedPunctuation() {
        val content = obj("value" to "brackets [[[{{{{ and a quote \"").toString()
        assertTrue(withinJsonDepth(content, 1))
        assertFalse(withinJsonDepth("[".repeat(1000) + "]".repeat(1000), 48))
        assertFalse(withinJsonDepth("{\"field\": [[}", 8))
    }

    @Test fun selectsAnActiveLongerCueEvenWhenTheLaterCueHasAlreadyEnded() {
        val active = CloudCue(15, 50, 800, "active", "")
        val queue = CueQueue(listOf(active, cue(2), cue(6)))
        assertEquals(active, queue.take(450))
        assertEquals(6L, queue.take(450)?.id)
    }

    @Test fun seeksReprioritizeCuesAndDuplicateIdsNeverRedispatch() = runBlocking {
        val overlapping = CloudCue(9, 300L, 400L, "other", "")
        val requested = mutableListOf<Long>()
        var position = 350L
        CloudQueue(1, 0).run(sample + overlapping + sample.first(), { position }, { item ->
            requested.add(item.id)
            "answer"
        }) { _, _ ->
            if (requested.size == 2) position = 720L
            true
        }
        assertEquals(listOf(3L, 9L, 7L, 8L, 1L, 2L, 4L, 5L, 6L), requested)
    }

    @Test fun independentRequestsStayBoundedAndOutOfOrderWritesKeepStableIds() = runBlocking {
        val inFlight = AtomicInteger()
        var peak = 0
        val output = linkedMapOf<Long, String>()
        CloudQueue(4, 2).run(sample, { 0L }, { item ->
            peak = maxOf(peak, inFlight.incrementAndGet())
            delay(if (item.id == 1L) 50 else 2)
            inFlight.decrementAndGet()
            "result-${item.id}"
        }) { item, text -> output[item.id] = text; true }
        assertEquals(4, peak)
        assertEquals(8, output.size)
        assertNotEquals(1L, output.keys.first())
        for ((id, text) in output) assertEquals("result-$id", text)
    }

    @Test fun rateLimitRespectsBackoffAndRetryBudget() = runBlocking {
        var calls = 0
        var now = 0L
        val waits = mutableListOf<Long>()
        val queue = CloudQueue(1, 2, { now }, { waits += it; now += it })
        queue.run(sample.take(1), { 0 }, {
            when (++calls) {
                1 -> throw httpFailure(429, "2")
                2 -> throw httpFailure(503, null)
                else -> "ok"
            }
        }) { _, _ -> true }
        assertEquals(3, calls)
        assertEquals(listOf(2000L, 1000L), waits)
    }

    @Test fun authRedirectAndMalformedRepliesHaltWithoutExtraSends() {
        for (code in listOf(401, 403, 400, 404, 302, 200, 408, 503, 429)) {
            var calls = 0
            var now = 0L
            val failure = assertThrows(CloudFailure::class.java) {
                runBlocking {
                    CloudQueue(1, 2, { now }, { now += it }).run(sample, { 0L }, {
                        calls++
                        if (code == 200) " " else throw httpFailure(code, null)
                    }) { _, _ -> fail(); false }
                }
            }
            assertEquals(if (code in setOf(408, 429, 503)) 3 else 1, calls)
            if (code == 200) assertEquals(CloudIssue.InvalidReply, failure.issue)
        }
    }

    @Test fun stoppingCancelsActiveRequestsAndRejectsLateReplies() = runBlocking {
        val first = CompletableDeferred<Unit>()
        var writes = 0
        var calls = 0
        val task = launch {
            CloudQueue(2, 2).run(sample, { 0L }, {
                calls++
                first.complete(Unit)
                withContext(NonCancellable) { delay(12); "late" }
            }) { _, _ -> writes++; true }
        }
        first.await()
        task.cancelAndJoin()
        assertTrue(calls in 1..2)
        assertEquals(0, writes)
    }

    @Test fun authenticationFailureCancelsSiblingsAndLeavesTheBacklogAlone() {
        val launched = mutableSetOf<Long>()
        val cancelled = mutableSetOf<Long>()
        val failure = assertThrows(CloudFailure::class.java) {
            runBlocking {
                val started = CompletableDeferred<Unit>()
                CloudQueue(4, 2).run(sample, { 0L }, { item ->
                    launched += item.id
                    if (launched.size == 4) started.complete(Unit)
                    if (item.id == 1L) {
                        started.await()
                        throw httpFailure(401, null)
                    }
                    try { awaitCancellation() }
                    finally { cancelled += item.id }
                }) { _, _ -> fail(); false }
            }
        }
        assertEquals(CloudIssue.Authentication, failure.issue)
        assertEquals(setOf(1L, 2L, 3L, 4L), launched)
        assertEquals(setOf(2L, 3L, 4L), cancelled)
    }

    @Test fun stoppingDuringBackoffReleasesTheRetryIndicatorWithoutSendingAgain() = runBlocking {
        val waiting = CompletableDeferred<Unit>()
        var calls = 0
        var retrying = 0
        val task = launch {
            CloudQueue(1, 2).run(sample, { 0L }, {
                calls++
                throw httpFailure(429, "30")
            }, { change ->
                retrying += change
                if (retrying > 0) waiting.complete(Unit)
            }) { _, _ -> fail(); false }
        }
        waiting.await()
        task.cancelAndJoin()
        assertEquals(1, calls)
        assertEquals(0, retrying)
    }

    @Test fun rejectedBatchDrainsAndReusesRepliesOnReplan() = runBlocking {
        val sent = mutableListOf<Long>()
        val replies = mutableMapOf<Long, String>()
        val items = sample.take(6)
        val queue = CloudQueue(2, 0)
        val accepted = queue.run(items, { 110L }, { cue ->
            sent += cue.id
            yield()
            cue.text
        }) { cue, text -> replies[cue.id] = text; false }
        assertFalse(accepted)
        assertEquals(listOf(1L, 2L), sent)
        assertEquals(2, replies.size)
        val writes = mutableMapOf<Long, String>()
        assertTrue(queue.run(items, { 410L }, { cue ->
            sent += cue.id
            cue.text
        }, savedReplies = replies) { cue, text -> writes[cue.id] = text; true })
        assertEquals(listOf(1L, 2L, 4L, 5L, 6L, 3L), sent)
        assertEquals(6, writes.size)
        assertEquals(replies[1L], writes[1L])
    }

    @Test fun savedRetryMarkerPreservesManualIntentAcrossReopen() {
        val pause = CloudPause(CloudIssue.Throttled, 1, 7, 22L, true)
        assertEquals(pause, CloudPause.decode(pause.encode()))
        assertNull(CloudPause.decode("invalid"))
    }

    @Test fun retryStateFollowsTheVisibleVersionAndActualMissingCount() {
        val paused = CloudPause(CloudIssue.Connection, 1, 4, version = "translation-1", target = "en")
        val view = obj("translation" to "translation-1", "required" to 100, "translated" to 88)
        assertEquals(11, paused.reconciled(SubtitleSnapshot(view), "en")?.pending)
        assertNull(paused.reconciled(SubtitleSnapshot(view), "ja"))
        assertNull(paused.reconciled(SubtitleSnapshot(view.put("translation", "translation-2")), "en"))
        view.put("translation", "translation-1").put("translated", 100)
        assertNull(paused.reconciled(SubtitleSnapshot(view), "en"))
        val line = obj("id" to 7, "start" to 0, "end" to 1, "translation" to "prior")
        view.put("rows", JSONArray().put(line))
        assertNull(paused.copy(cue = 7).reconciled(SubtitleSnapshot(view), "en"))
        assertNotNull(paused.copy(cue = 7, replacing = true).reconciled(SubtitleSnapshot(view), "en"))
        line.put("translation", "")
        assertEquals(0, paused.copy(allLanguages = true).reconciled(SubtitleSnapshot(view), "en")?.pending)
        assertNull(paused.copy(cue = 22).reconciled(SubtitleSnapshot(view), "en"))
        assertEquals(paused, CloudPause.decode(paused.encode()))
    }

    @Test fun newlyRecognizedSeekWindowRefreshesAfterOnlyTheInFlightCohort() = runBlocking {
        val original = (1L..1000L).map(::cue)
        var refresh = false
        val sent = mutableListOf<Long>()
        val written = mutableSetOf<Long>()
        val queue = CloudQueue(4, 0)
        queue.run(original, { 0L }, {
            sent.add(it.id)
            if (sent.size == 4) refresh = true
            yield()
            "ok"
        }, refreshRequested = { refresh }) { item, _ -> written.add(item.id) }
        assertEquals(4, sent.size)
        assertEquals(sent.toSet(), written)
        val latest = cue(1001L)
        val next = original.filterNot { it.id in written } + latest
        queue.run(next, { latest.start }, { sent.add(it.id); "ok" }) { item, _ -> written.add(item.id) }
        assertEquals(1001L, sent[4])
        assertEquals(1001, sent.size)
        assertEquals(1001, written.size)
    }
}
