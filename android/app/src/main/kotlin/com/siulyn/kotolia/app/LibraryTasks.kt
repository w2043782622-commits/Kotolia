package com.siulyn.kotolia.app

import com.siulyn.kotolia.core.LibraryTask
import com.siulyn.kotolia.core.TaskOutcome
import com.siulyn.kotolia.R
import com.siulyn.kotolia.core.CoreFailure
import com.siulyn.kotolia.diagnostics.Diagnostics
import com.siulyn.kotolia.subtitles.pollCaptionTask
import kotlinx.coroutines.*

internal fun LibraryStore.runLibraryTask(
    kind: LibraryTask, label: String, translating: Boolean,
    work: suspend () -> Unit,
) {
    val run = tasks.begin(kind, id, studioRevision, label)
    if (run == null) {
        note = message(R.string.wait_for_the_current_task_to_finish)
        return
    }
    launch {
        run.worker = currentCoroutineContext().job
        Diagnostics.event("task.started")
        val status = launch { pollCaptionTask(translating) }
        var outcome: TaskOutcome = TaskOutcome.Succeeded
        try {
            tasks.started(run)
            work()
        } catch (error: Exception) {
            // The core can report a requested stop as a failed call.
            if (!stopping && error !is CancellationException) {
                outcome = TaskOutcome.Failed((error as? CoreFailure)?.code)
                if (!run.captions || run.matches(id, studioRevision)) throw error
                return@launch
            }
            outcome = TaskOutcome.Cancelled
            throw CancellationException("Stopped", error)
        } finally {
            status.cancel()
            tasks.finish(run, outcome) { result ->
                Diagnostics.event(when (result) {
                    TaskOutcome.Succeeded -> "task.completed"
                    TaskOutcome.Cancelled -> "task.cancelled"
                    is TaskOutcome.Failed -> "task.failed"
                })
                status.join()
                finishCaptions()
                reload()
                if (run.matches(id, studioRevision)) refreshSubtitles(run.media, confirmed = true)
            }
        }
    }
}

internal fun LibraryStore.stopLibraryTask() {
    val run = tasks.stop() ?: return
    cloud.cancel()
    // A late global cancel must never reach the next owner of the native worker.
    val connection = captionTask.connection.getAndSet(null)
    run.cancellation = launch {
        coroutineScope {
            if (connection != null) launch(Dispatchers.IO) { runCatching { connection.disconnect() } }
            try {
                if (run.usesCore && run.worker?.isActive == true) request("cancel")
            } finally {
                run.worker?.cancel()
            }
        }
    }
}
