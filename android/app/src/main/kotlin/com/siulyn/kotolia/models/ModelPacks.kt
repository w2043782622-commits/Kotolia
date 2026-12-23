package com.siulyn.kotolia.models

import androidx.core.content.edit
import com.siulyn.kotolia.R
import com.siulyn.kotolia.core.checkForUser
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.CoreFailure
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s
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

internal fun LibraryStore.acquireModels(plan: ModelPlan) {
    if (busy.isNotEmpty() || !plan.available) return
    perform(message(R.string.preparing_model)) {
        downloadModels(plan)
        note = message(if (plan.activate) R.string.pack_applied else R.string.resources_ready)
    }
}

internal suspend fun LibraryStore.installMissingModels(missing: List<RowData>) {
    if (missing.isNotEmpty()) downloadModels(ModelPlan.prepare(missing))
}

private suspend fun LibraryStore.downloadModels(plan: ModelPlan) {
    checkForUser(plan.available) { message(R.string.requires_64_bit) }
    val setup = plan.key
    val remaining = plan.remaining
    val previous = packDownload?.takeIf { it.id == setup }
    val total = maxOf(remaining, previous?.total ?: 0L)
    val base = total - remaining
    packDownload = PackDownload(setup, total, maxOf(base, previous?.bytes ?: 0L))
    prefs.edit { remove("pausedPack") }
    try {
        var offset = base
        for (model in plan.members.missing) {
            currentCoroutineContext().ensureActive()
            packDownload = packDownload?.copy(verifying = false)
            install(model, offset)
            offset += model.optLong("size")
        }
        currentCoroutineContext().ensureActive()
        if (plan.activate) {
            if (plan.members.any { it.s("category") == "translation" && it.s("id") != modelId("translation") })
                request("releaseTranslation")
            currentCoroutineContext().ensureActive()
            prefs.edit {
                if (setup.startsWith("select:")) remove("modelPack") else putString("modelPack", setup)
                plan.members.forEach { putString(it.s("category"), it.s("id")) }
            }
            if (setup.startsWith("select:") && plan.members.single().s("category") == "translation" && cloud.enabled)
                cloud.disable()
        }
        finishSplitOverlap(plan.members)
        packDownload = null
    } finally {
        packDownload?.let { pending ->
            packDownload = pending.copy(paused = true, verifying = false)
            prefs.edit {
                putString("pausedPack", setup)
                putLong("packTotal", total)
                putLong("packBytes", pending.bytes)
            }
        }
    }
}

internal suspend fun LibraryStore.install(m: RowData, packOffset: Long? = null) {
    var offset = packOffset
    checkForUser(!m.optBoolean("unavailable")) { message(R.string.requires_64_bit) }
    for (artifact in m.list("artifacts")) {
        busy = localizedContext.getString(R.string.downloading_model, m.s("name"))
        val file = File(root, "incoming/" + artifact.s("artifactId"))
        val start = offset
        val size = artifact.getLong("transferSizeBytes")
        offset = start?.plus(size)
        if (file.length() == size) {
            if (offset != null) packDownload = packDownload?.copy(bytes = offset)
            continue
        }
        val mirrors = artifact.list("mirrors")
        for ((index, mirror) in mirrors.withIndex()) {
            try {
                transfer(mirror.s("url"), file, size, packOffset = start)
                if (offset != null) packDownload = packDownload?.copy(bytes = offset)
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
    if (packOffset != null) packDownload = packDownload?.copy(verifying = true)
    busy = message(R.string.verifying_model)
    try {
        request("install", "id" to m.s("id"))
    } catch (e: IllegalStateException) {
        if (e is CoreFailure && e.code == "model_verification_failed")
            m.list("artifacts").forEach {
                File(root, "incoming/" + it.s("artifactId")).delete()
            }
        throw e
    }
}
