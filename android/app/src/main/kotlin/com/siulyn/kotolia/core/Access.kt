package com.siulyn.kotolia.core

import android.content.Context
import android.content.SharedPreferences
import androidx.annotation.StringRes
import kotlinx.coroutines.Job

/*
 * What a feature may use without seeing the rest of the app. LibraryStore implements these contracts.
 * Take the smallest one that fits, so a screen or worker can be read and tested on its own.
 */

/** Transient notes, localized text and work that reports its own failures. */
internal interface Messenger {
    /** Follows the language chosen in the app, unlike the application context on older systems. */
    val localizedContext: Context
    var note: String
    fun message(@StringRes id: Int): String
    /** Labels saved by the core in English or in an older localized form. */
    fun coreLabel(raw: String) = localizedCoreMessage(raw, ::message)
    fun launch(work: suspend () -> Unit): Job
}

internal interface SettingsAccess {
    val prefs: SharedPreferences
}

internal interface CoreAccess {
    /** For workers that own a wire protocol. Everything else sends a [CoreCommand]. */
    suspend fun request(op: String, vararg args: Pair<String, Any>): RowData
    suspend fun request(command: CoreCommand): RowData
}

/** The library snapshot and the actions that replace it. */
internal interface LibraryAccess : CoreAccess, Messenger, SettingsAccess {
    val state: LibrarySnapshot
    val media: List<RowData> get() = state.media
    val playableMedia: List<RowData> get() = media + state.streams
    val models: List<ModelRecord> get() = state.models

    suspend fun reload()

    fun change(command: CoreCommand) = launch {
        request(command)
        reload()
    }
}
