package com.siulyn.kotolia.models

import com.siulyn.kotolia.core.Settings
import com.siulyn.kotolia.core.get
import com.siulyn.kotolia.core.set
import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.edit

/** A pack can resume only against its original catalog selection. */
internal class ModelManager(initial: PackDownload?) {
    var download by mutableStateOf(initial)
        private set

    fun begin(id: String, remaining: Long): Long {
        val previous = download?.takeIf { it.id == id }
        val total = maxOf(remaining, previous?.total ?: 0L)
        val base = total - remaining
        download = PackDownload(id, total, maxOf(base, previous?.bytes ?: 0L))
        return base
    }

    fun verifying(value: Boolean) {
        download = download?.copy(verifying = value)
    }

    fun received(bytes: Long) {
        val current = download ?: return
        if (!current.paused && !current.verifying) download = current.copy(bytes = bytes)
    }

    fun pause(): PackDownload? {
        download = download?.copy(paused = true, verifying = false)
        return download
    }

    fun clear() {
        download = null
    }
}

internal fun SharedPreferences.pausedModelPack(): PackDownload? =
    this[Settings.pausedPack]?.let {
        PackDownload(it, this[Settings.packTotal], this[Settings.packBytes], paused = true)
    }

internal fun SharedPreferences.saveModelCheckpoint(pending: PackDownload) = edit {
    this[Settings.pausedPack] = pending.id
    this[Settings.packTotal] = pending.total
    this[Settings.packBytes] = pending.bytes
}
