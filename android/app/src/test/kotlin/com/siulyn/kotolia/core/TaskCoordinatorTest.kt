package com.siulyn.kotolia.core

import kotlinx.coroutines.*
import org.junit.Assert.*
import org.junit.Test

class TaskCoordinatorTest {
    @Test fun allOperationsKeepExclusiveOwnershipUntilCleanup() = runBlocking {
        for (kind in LibraryTask.entries) {
            val tasks = TaskCoordinator()
            val run = requireNotNull(tasks.begin(kind, "A", 2, ""))
            assertTrue(tasks.busy)
            assertEquals(TaskPhase.Preparing, tasks.phase)
            assertEquals(kind != LibraryTask.Cloud, run.usesCore)
            tasks.started(run)
            tasks.label = "Changed"
            assertEquals(TaskPhase.Running, tasks.phase)
            for (other in LibraryTask.entries) assertNull(tasks.begin(other, "B", 3, ""))
            assertSame(run, tasks.stop())
            assertNull(tasks.stop())
            tasks.started(run)
            assertEquals(TaskPhase.Cancelling, tasks.phase)
            tasks.finish(run, TaskOutcome.Failed("audio_decode_failed")) {
                assertNull(tasks.stop())
                assertNull(tasks.begin(kind, "A", 2, ""))
            }
            assertEquals(TaskOutcome.Cancelled, tasks.lastOutcome)
            assertFalse(tasks.busy)
        }
    }

    @Test fun lateCleanupCannotReleaseAnotherOwnerEvenOnTheSameMedia() = runBlocking {
        val tasks = TaskCoordinator()
        val old = requireNotNull(tasks.begin(LibraryTask.Watch, "A", 1, ""))
        assertSame(old, tasks.stop())
        tasks.finish(old, TaskOutcome.Cancelled)
        val current = requireNotNull(tasks.begin(LibraryTask.Watch, "A", 3, ""))
        assertFalse(tasks.ownsSelection("A", 1))
        assertTrue(tasks.ownsSelection("A", 3))
        assertFalse(old.matches("A", 3))
        assertFalse(old.matches("B", 1))
        assertTrue(current.matches("A", 3))
        tasks.finish(old, TaskOutcome.Succeeded) { fail("Stale cleanup ran") }
        assertSame(current, tasks.owner)
        tasks.finish(current, TaskOutcome.Failed("source_changed"))
        assertEquals(TaskOutcome.Failed("source_changed"), tasks.lastOutcome)
        assertEquals(TaskPhase.Idle, tasks.phase)
    }

    @Test fun globalCancelMustFinishAndFailedRefreshCannotBlockTheNextTask() = runBlocking {
        val tasks = TaskCoordinator()
        val run = requireNotNull(tasks.begin(LibraryTask.Models, "A", 1, ""))
        assertSame(run, tasks.stop())
        val cancel = CompletableDeferred<Unit>()
        run.cancellation = cancel
        var refreshed = false
        val finishing = launch(start = CoroutineStart.UNDISPATCHED) {
            try {
                tasks.finish(run, TaskOutcome.Succeeded) { result ->
                    assertEquals(TaskOutcome.Cancelled, result)
                    refreshed = true
                    error("Synthetic refresh failure")
                }
                fail("Refresh failure disappeared")
            } catch (_: IllegalStateException) { }
        }
        assertFalse(refreshed)
        assertEquals(TaskPhase.Finishing, tasks.phase)
        assertNull(tasks.begin(LibraryTask.Import, "B", 2, ""))
        cancel.complete(Unit)
        finishing.join()
        assertTrue(refreshed)
        assertNull(run.cancellation)
        assertNotNull(tasks.begin(LibraryTask.Import, "B", 2, ""))
    }
}
