package com.siulyn.kotolia.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.withContext

/** One foreground operation owns the shared worker through cancellation and the last refresh. */
internal enum class LibraryTask { Import, Copy, Models, Inference, Watch, Cloud }
internal enum class TaskPhase { Idle, Preparing, Running, Cancelling, Finishing }
internal sealed interface TaskOutcome {
    data object Succeeded : TaskOutcome
    data object Cancelled : TaskOutcome
    data class Failed(val code: String? = null) : TaskOutcome
}

internal class TaskRun(val kind: LibraryTask, val media: String, val revision: Long) {
    var worker: Job? = null
    var cancellation: Job? = null
    val captions get() = kind == LibraryTask.Watch || kind == LibraryTask.Inference || kind == LibraryTask.Cloud
    val usesCore get() = kind != LibraryTask.Cloud
    fun matches(id: String, version: Long) = media == id && revision == version
}

/** Main-thread only. A run's identity, never a translated label, controls admission. */
internal class TaskCoordinator {
    var owner by mutableStateOf<TaskRun?>(null)
        private set
    var phase by mutableStateOf(TaskPhase.Idle)
        private set
    var lastOutcome: TaskOutcome? = null
        private set
    var label by mutableStateOf("")
    var progress by mutableFloatStateOf(0f)
    val busy get() = owner != null
    val stopping get() = phase == TaskPhase.Cancelling || owner?.cancellation != null

    // A reader may start after a selection has already changed, including A -> B -> A.
    fun ownsSelection(media: String, revision: Long) = owner?.matches(media, revision) == true

    fun begin(kind: LibraryTask, media: String, revision: Long, text: String): TaskRun? {
        if (busy) return null
        label = text
        progress = 0f
        phase = TaskPhase.Preparing
        return TaskRun(kind, media, revision).also { owner = it }
    }

    fun started(run: TaskRun) {
        if (owner === run && phase == TaskPhase.Preparing) phase = TaskPhase.Running
    }

    fun stop(): TaskRun? {
        if (phase != TaskPhase.Preparing && phase != TaskPhase.Running) return null
        phase = TaskPhase.Cancelling
        return owner
    }

    /** Never hand the unscoped native cancel or a late refresh to the next owner. */
    suspend fun finish(run: TaskRun, result: TaskOutcome, cleanup: suspend (TaskOutcome) -> Unit = {}) {
        if (owner !== run || phase == TaskPhase.Finishing) return
        val outcome = if (phase == TaskPhase.Cancelling) TaskOutcome.Cancelled else result
        lastOutcome = outcome
        phase = TaskPhase.Finishing
        try {
            withContext(NonCancellable) {
                run.cancellation?.join()
                cleanup(outcome)
            }
        } finally {
            run.worker = null
            run.cancellation = null
            label = ""
            owner = null
            phase = TaskPhase.Idle
        }
    }
}
