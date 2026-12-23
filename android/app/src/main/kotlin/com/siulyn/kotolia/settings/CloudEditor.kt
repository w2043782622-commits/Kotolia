package com.siulyn.kotolia.settings

import com.siulyn.kotolia.cloud.CloudHost
import androidx.compose.runtime.*
import com.siulyn.kotolia.R
import com.siulyn.kotolia.cloud.*
import kotlinx.coroutines.*

internal enum class CloudAction { Enable, Save, Test, ListModels, Delete }

/** Ephemeral form state. In particular the password never enters a saved-state Bundle. */
@Stable
internal class CloudEditor(private val store: CloudHost, private val scope: CoroutineScope, initialId: String?) {
    private val service = store.cloud
    private var worker: Job? = null
    var id by mutableStateOf(initialId)
        private set
    val saved get() = service.profiles[id]
    val active get() = id != null && service.enabled && service.selectedId == id
    var draft by mutableStateOf(saved ?: CloudProfile())
        private set
    var entered by mutableStateOf("")
        private set
    var pending by mutableStateOf<CloudAction?>(null)
        private set
    var verified by mutableStateOf<CloudProfile?>(null)
        private set
    var models by mutableStateOf(emptyList<String>())
        private set
    var error by mutableStateOf("")
        private set
    var busy by mutableStateOf(false)
        private set

    val savedKey get() = saved?.address?.let {
        runCatching { endpoint(draft.address) == it }.getOrDefault(false)
    } == true

    fun update(value: CloudProfile) {
        if (value.address != draft.address || value.deepSeek != draft.deepSeek) {
            entered = ""
            models = emptyList()
        }
        draft = value
        error = ""
    }

    fun editKey(value: String) {
        entered = value
        error = ""
    }

    fun preset(deepSeek: Boolean) {
        if (draft.deepSeek == deepSeek) return
        val previous = saved?.takeIf { it.deepSeek == deepSeek }
        update(previous ?: if (deepSeek) CloudProfile() else CloudProfile("", "", "", deepSeek = false))
    }

    fun dismiss() { pending = null; models = emptyList(); verified = null }

    fun selectModel(name: String) {
        update(draft.copy(model = name))
        dismiss()
    }

    fun disable() {
        worker?.cancel()
        service.disable()
        store.note = store.message(R.string.cloud_disabled)
    }

    fun request(action: CloudAction) {
        if (busy) return
        when (action) {
            CloudAction.Delete -> pending = action
            CloudAction.ListModels -> run {
                endpoint(draft.address)
                if (!savedKey && entered.isBlank()) throw CloudFailure(CloudIssue.Credential)
                pending = action
            }
            else -> run {
                val profile = store.validateCloudProfile(draft)
                if (!savedKey && entered.isBlank()) throw CloudFailure(CloudIssue.Credential)
                if (action == CloudAction.Save) save(profile, false)
                else {
                    verified = profile
                    pending = action
                }
            }
        }
    }

    fun confirm() {
        val action = pending ?: return
        val config = verified
        dismiss()
        run {
            when (action) {
                CloudAction.Enable -> save(checkNotNull(config), true)
                CloudAction.Test -> {
                    store.testCloudConnection(checkNotNull(config), entered, id)
                    store.note = store.message(R.string.cloud_test_success)
                }
                CloudAction.ListModels -> models = store.listCloudModels(draft.address, entered, id)
                CloudAction.Delete -> {
                    service.delete(id)
                    id = null
                    update(CloudProfile())
                    entered = ""
                    store.note = store.message(R.string.cloud_deleted)
                }
                CloudAction.Save -> Unit
            }
        }
    }

    private suspend fun save(profile: CloudProfile, enable: Boolean) {
        id = service.save(profile, entered, enable, id)
        entered = ""
        update(profile)
        store.note = store.message(if (enable) R.string.cloud_enabled else R.string.cloud_saved)
    }

    private fun run(action: suspend () -> Unit) {
        if (busy) return
        busy = true
        error = ""
        worker = scope.launch {
            try { action() }
            catch (cancel: CancellationException) { throw cancel }
            catch (failure: CloudFailure) { error = store.cloudMessage(failure); store.note = error }
            catch (_: Exception) { error = store.message(R.string.cloud_unsupported); store.note = error }
            finally { busy = false }
        }
    }
}
