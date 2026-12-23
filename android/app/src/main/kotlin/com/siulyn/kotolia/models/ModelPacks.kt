package com.siulyn.kotolia.models

import com.siulyn.kotolia.core.CoreCommand
import com.siulyn.kotolia.core.Settings
import com.siulyn.kotolia.core.set
import com.siulyn.kotolia.core.remove
import com.siulyn.kotolia.core.ModelRecord
import androidx.core.content.edit
import com.siulyn.kotolia.R
import com.siulyn.kotolia.core.checkForUser
import com.siulyn.kotolia.core.LibraryTask
import com.siulyn.kotolia.core.CoreFailure
import com.siulyn.kotolia.diagnostics.Diagnostics
import com.siulyn.kotolia.downloads.transfer
import java.io.File
import kotlinx.coroutines.*

internal data class PackDownload(
    val id: String, val total: Long, val bytes: Long,
    val paused: Boolean = false, val verifying: Boolean = false,
) {
    val fraction get() = (bytes.toDouble() / total.coerceAtLeast(1)).coerceIn(0.0, 1.0)
}

internal fun ModelHost.acquireModels(plan: ModelPlan) {
    if (taskRunning || !plan.available) return
    perform(LibraryTask.Models, message(R.string.preparing_model)) {
        downloadModels(plan)
        note = message(if (plan.activate) R.string.pack_applied else R.string.resources_ready)
    }
}

internal suspend fun ModelHost.installMissingModels(missing: List<ModelRecord>) {
    if (missing.isNotEmpty()) downloadModels(ModelPlan.prepare(missing))
}

private suspend fun ModelHost.downloadModels(plan: ModelPlan) {
    checkForUser(plan.available) { message(R.string.requires_64_bit) }
    val setup = plan.key
    val remaining = plan.remaining
    val base = modelManager.begin(setup, remaining)
    prefs.edit { remove(Settings.pausedPack) }
    try {
        var offset = base
        for (model in plan.members.missing) {
            currentCoroutineContext().ensureActive()
            modelManager.verifying(false)
            install(model, offset)
            offset += model.transferBytes
        }
        currentCoroutineContext().ensureActive()
        if (plan.activate) {
            if (plan.members.any { it.category == "translation" && it.id != modelId("translation") })
                request(CoreCommand.Models.releaseTranslation)
            currentCoroutineContext().ensureActive()
            prefs.edit {
                if (setup.startsWith("select:")) remove(Settings.modelPack) else this[Settings.modelPack] = setup
                plan.members.forEach { set(Settings.model(it.category), it.id) }
            }
            if (setup.startsWith("select:") && plan.members.single().category == "translation" && cloud.enabled)
                cloud.disable()
        }
        finishSplitOverlap(plan.members)
        modelManager.clear()
    } finally {
        modelManager.pause()?.let { prefs.saveModelCheckpoint(it) }
    }
}

internal suspend fun ModelHost.install(m: ModelRecord, packOffset: Long? = null) {
    var offset = packOffset
    checkForUser(!m.unavailable) { message(R.string.requires_64_bit) }
    for (artifact in m.artifacts) {
        taskLabel = localizedContext.getString(R.string.downloading_model, m.name)
        val file = File(root, "incoming/" + artifact.id)
        val start = offset
        val size = artifact.transferBytes
        offset = start?.plus(size)
        if (file.length() == size) {
            if (offset != null) modelManager.received(offset)
            continue
        }
        val mirrors = artifact.mirrors
        for ((index, mirror) in mirrors.withIndex()) {
            try {
                transfer(mirror, file, size, report = start?.let { base ->
                    { count ->
                        modelManager.received(base + count)
                        progress = packDownload?.fraction?.toFloat() ?: 0f
                    }
                })
                if (offset != null) modelManager.received(offset)
                break
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                if (index == mirrors.lastIndex) throw e
                Diagnostics.event("transfer.retry", index + 1)
            }
        }
    }
    currentCoroutineContext().ensureActive()
    if (packOffset != null) modelManager.verifying(true)
    taskLabel = message(R.string.verifying_model)
    try {
        request(CoreCommand.Models.install(m.id))
    } catch (e: IllegalStateException) {
        if (e is CoreFailure && e.code == "model_verification_failed")
            m.artifacts.forEach {
                File(root, "incoming/" + it.id).delete()
            }
        throw e
    }
}
