package com.siulyn.kotolia.downloads

import kotlinx.coroutines.*
import org.junit.Assert.*
import org.junit.Test

class DownloadBudgetTest {
    @Test fun videosShareRequestSlots() = runBlocking {
        var active = 0
        var peak = 0
        val pool = VideoRequests()
        val budgets = List(6) { DownloadBudget(pool) }
        coroutineScope {
            for (budget in budgets) repeat(16) {
                launch {
                    budget.run {
                        active++
                        peak = maxOf(peak, active)
                        try { yield() } finally { active-- }
                    }
                }
            }
        }
        assertEquals(28, peak)
        assertEquals(0, active)
    }

    @Test fun playbackHasDedicatedSlotsDuringLiveResize() = runBlocking {
        val pool = VideoRequests()
        assertEquals(listOf(8, 16, 24, 32, 48, 64), VideoRequests.choices)
        assertEquals(32, VideoRequests.valid(0))
        val release = CompletableDeferred<Unit>()
        var downloads = 0
        var playback = 0
        fun request(player: Boolean) = launch(start = CoroutineStart.UNDISPATCHED) {
            DownloadBudget(pool).run(playback = player) {
                if (player) playback++ else downloads++
                try { release.await() } finally {
                    if (player) playback-- else downloads--
                }
            }
        }
        val workers = List(64) { request(false) }
        assertEquals(28, downloads)
        val players = List(5) { request(true) }
        assertEquals(4, playback)
        players.first().cancelAndJoin()
        yield()
        assertEquals(4, playback)
        pool.resize(64)
        yield()
        assertEquals(60, downloads)
        pool.resize(8)
        assertEquals(60, downloads)
        workers.take(57).forEach { it.cancelAndJoin() }
        yield()
        assertEquals(4, downloads)
        assertEquals(4, playback)
        release.complete(Unit)
        (workers + players).joinAll()
        assertEquals(0, downloads + playback)
    }

    @Test fun throttlingReducesConcurrencyAndRetries() = runBlocking {
        val budget = DownloadBudget()
        var attempts = 0
        budget.run {
            attempts++
            if (attempts == 1) throw DownloadThrottle()
        }
        assertEquals(2, attempts)
        assertTrue(budget.limited)
        var active = 0
        coroutineScope {
            repeat(6) {
                launch {
                    budget.run {
                        assertEquals(0, active++)
                        yield()
                        active--
                    }
                }
            }
        }
    }
}
