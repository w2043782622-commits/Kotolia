package com.siulyn.kotolia.cloud

import java.util.TreeMap
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
import kotlinx.coroutines.*

internal class CloudCue(
    val id: Long, val start: Long, val end: Long, val text: String, val previous: String,
)

/** Choose again after each completion. Equal timestamps from overlapping speakers retain separate IDs. */
internal class CueQueue(items: List<CloudCue>) {
    private val pending = TreeMap<Long, MutableList<CloudCue>>()
    private val longest = items.maxOfOrNull { it.end - it.start } ?: 0L
    init {
        val seen = hashSetOf<Long>()
        for (item in items) if (seen.add(item.id)) pending.getOrPut(item.start) { mutableListOf() }.add(item)
    }

    @Synchronized
    fun take(position: Long): CloudCue? {
        var groupAtTime = pending.floorEntry(position)
        var active: CloudCue? = null
        while (groupAtTime != null && position - groupAtTime.key < longest) {
            active = groupAtTime.value.firstOrNull { it.end > position }
            if (active != null) break
            groupAtTime = pending.lowerEntry(groupAtTime.key)
        }
        val cue = active ?: pending.ceilingEntry(position)?.value?.firstOrNull()
            ?: pending.firstEntry()?.value?.firstOrNull() ?: return null
        val group = pending.getValue(cue.start)
        group.remove(cue)
        if (group.isEmpty()) pending.remove(cue.start)
        return cue
    }
}

/** Network retries apply only before write-back. On rejection drain already issued replies before replanning. */
internal class CloudQueue(
    private val concurrency: Int, private val retries: Int,
    private val nowMs: () -> Long = { System.nanoTime() / 1_000_000L },
    private val waitMs: suspend (Long) -> Unit = { delay(it) },
) {
    private val throttledUntil = AtomicLong(Long.MIN_VALUE)

    private suspend fun respectRateLimit() {
        while (true) {
            val now = nowMs()
            val until = throttledUntil.get()
            if (until <= now) return
            waitMs(until - now)
        }
    }

    private suspend fun retrying(onWaiting: (Int) -> Unit, send: suspend () -> String): String {
        var attempt = 0
        while (true) {
            currentCoroutineContext().ensureActive()
            try {
                return send().trim().ifBlank { throw CloudFailure(CloudIssue.InvalidReply) }
            } catch (failure: CloudFailure) {
                if (!failure.issue.retry || attempt >= retries) throw failure
                val backoff = maxOf(500L shl attempt, failure.retryAfterMs)
                attempt++
                onWaiting(1)
                try {
                    if (failure.issue == CloudIssue.Throttled) {
                        val deadline = nowMs() + backoff
                        throttledUntil.updateAndGet { maxOf(it, deadline) }
                    } else waitMs(backoff)
                    respectRateLimit()
                } finally { onWaiting(-1) }
            }
        }
    }

    suspend fun run(
        items: List<CloudCue>, position: () -> Long,
        send: suspend (CloudCue) -> String,
        onWaiting: (Int) -> Unit = {},
        refreshRequested: () -> Boolean = { false },
        savedReplies: Map<Long, String> = emptyMap(),
        commit: suspend (CloudCue, String) -> Boolean,
    ): Boolean {
        val queue = CueQueue(items)
        val accepted = AtomicBoolean(true)
        coroutineScope {
            repeat(minOf(items.size, concurrency)) {
                launch {
                    while (isActive) {
                        respectRateLimit()
                        ensureActive()
                        // Let the current requests settle, then replan with the newly recognized window.
                        if (!accepted.get() || refreshRequested()) return@launch
                        val cue = queue.take(position()) ?: return@launch
                        val answer = savedReplies[cue.id] ?: retrying(onWaiting) { send(cue) }
                        ensureActive()
                        if (!commit(cue, answer)) accepted.set(false)
                    }
                }
            }
        }
        return accepted.get()
    }
}
