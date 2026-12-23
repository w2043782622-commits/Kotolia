package com.siulyn.kotolia.cloud

import com.siulyn.kotolia.core.SubtitleSnapshot
import android.content.SharedPreferences
import androidx.compose.runtime.*
import androidx.core.content.edit
import java.util.UUID
import kotlinx.coroutines.*
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

internal data class CloudPause(
    val issue: CloudIssue, val failed: Int, val pending: Int, val cue: Long? = null, val allLanguages: Boolean = false,
    val version: String? = null, val target: String = "", val replacing: Boolean = false,
) {
    fun encode() = listOf(
        issue.name, failed, pending, cue ?: 0L, allLanguages, version ?: "*", target, replacing,
    ).joinToString("|")

    /** ASR may add lines after a failure, or another run may finish an interrupted write. */
    fun reconciled(view: SubtitleSnapshot, language: String): CloudPause? {
        if (version != null && version != view.version.translation || target.isNotEmpty() && target != language)
            return null
        if (view.version.translationPaused) return null
        if (cue != null) {
            val row = view.timeline.rows.find { it.id == cue } ?: return null
            if (!replacing && row.translation.isNotBlank()) return null
            return this
        }
        val remaining = if (allLanguages) view.timeline.rows.count { it.translation.isBlank() }
            else view.requiredCount.toInt() - view.translatedCount.toInt()
        if (remaining <= 0) return null
        val errors = failed.coerceIn(0, remaining)
        return copy(failed = errors, pending = remaining - errors)
    }

    companion object {
        fun decode(raw: String): CloudPause? = runCatching {
            val fields = raw.split('|')
            CloudPause(
                CloudIssue.valueOf(fields[0]), fields[1].toInt(), fields[2].toInt(),
                fields[3].toLong().takeIf { it > 0 }, fields[4].toBoolean(),
                fields.getOrNull(5)?.takeUnless { it == "*" }, fields.getOrNull(6).orEmpty(),
                fields.getOrNull(7).toBoolean(),
            )
        }.getOrNull()
    }
}

/** Only settings and encrypted credentials live here. Subtitle text and version ownership stay in the core. */
internal class CloudService(
    private val prefs: SharedPreferences, val transport: CloudTransport,
    private val vault: CredentialStorage = CredentialVault(),
) {
    private val keyAccess = Mutex()
    private var settingsRevision = 0L
    private var active: Job? = null
    // Keep the single-service key names readable in place on upgrade.
    private fun field(name: String, id: String) = if (id == "legacy") name else "$name.$id"
    var profiles by mutableStateOf(buildMap<String, CloudProfile> {
        CloudProfile.decode(prefs.getString("profile", null))?.let { put("legacy", it) }
        for ((key, value) in prefs.all.toSortedMap()) {
            if (key.startsWith("profile.") && value is String)
                CloudProfile.decode(value)?.let { put(key.removePrefix("profile."), it) }
        }
    })
        private set
    var selectedId by mutableStateOf(prefs.getString("selected", "legacy")?.takeIf { it in profiles })
        private set
    val profile get() = profiles[selectedId]
    var enabled by mutableStateOf(profile != null && prefs.getBoolean("enabled", false))
        private set
    private val holds = mutableStateMapOf<String, CloudPause>().apply {
        for ((key, value) in prefs.all) {
            if (key.startsWith("paused.") && value is String)
                CloudPause.decode(value)?.let { put(key.removePrefix("paused."), it) }
        }
    }

    fun paused(view: SubtitleSnapshot, target: String): CloudPause? =
        if (enabled) holds[view.version.run]?.reconciled(view, target) else null

    fun pause(run: String, failure: CloudPause?) {
        if (failure == null) {
            holds.remove(run)
            prefs.edit { remove("paused.$run") }
        } else {
            holds[run] = failure
            prefs.edit { putString("paused.$run", failure.encode()) }
        }
    }

    suspend fun credential(address: String, entered: String = "", id: String? = selectedId): Credential {
        if (entered.isNotBlank()) return Credential(entered)
        if (id == null || profiles[id]?.address != address) throw CloudFailure(CloudIssue.Credential)
        return secure { vault.open(address, prefs.getString(field("sealed", id), null).orEmpty()) }
    }

    suspend fun save(config: CloudProfile, entered: String, activate: Boolean, id: String? = selectedId): String {
        if (id != null && id !in profiles) throw CloudFailure(CloudIssue.Configuration)
        val revision = ++settingsRevision
        val secret = credential(config.address, entered, id)
        val cipher = secure { vault.seal(config.address, secret) }
        currentCoroutineContext().ensureActive()
        if (settingsRevision != revision) throw CancellationException()
        val key = id ?: UUID.randomUUID().toString()
        val select = activate || selectedId == null || key == selectedId
        if (select) cancel()
        prefs.edit {
            putString(field("profile", key), config.encode())
            putString(field("sealed", key), cipher)
            if (select) {
                putString("selected", key)
                putBoolean("enabled", activate)
            }
        }
        profiles = profiles + (key to config)
        if (select) {
            selectedId = key
            enabled = activate
        }
        return key
    }

    fun disable() {
        settingsRevision++
        enabled = false
        cancel()
        prefs.edit { putBoolean("enabled", false) }
    }

    suspend fun delete(id: String? = selectedId) {
        if (id == null || id !in profiles) return
        settingsRevision++
        val last = profiles.size == 1
        if (id == selectedId) {
            cancel()
            enabled = false
            selectedId = null
            holds.clear()
        }
        profiles = profiles - id
        prefs.edit {
            if (last) clear() else {
                remove(field("profile", id))
                remove(field("sealed", id))
                if (selectedId == null) {
                    putString("selected", "")
                    putBoolean("enabled", false)
                    prefs.all.keys.filter { it.startsWith("paused.") }.forEach { remove(it) }
                }
            }
        }
        if (last) withContext(NonCancellable) { secure { vault.delete() } }
    }

    fun cancel() { active?.cancel() }

    suspend fun whileEnabled(block: suspend (CloudProfile) -> Unit) = coroutineScope {
        val current = profile?.takeIf { enabled } ?: return@coroutineScope
        val job = currentCoroutineContext().job
        active = job
        try {
            block(current)
        } finally {
            if (active === job) active = null
        }
    }

    private suspend fun <T> secure(action: () -> T): T = keyAccess.withLock {
        try { withContext(Dispatchers.IO) { action() } }
        catch (cancel: CancellationException) { throw cancel }
        catch (failure: CloudFailure) { throw failure }
        catch (_: Exception) { throw CloudFailure(CloudIssue.Storage) }
    }
}
