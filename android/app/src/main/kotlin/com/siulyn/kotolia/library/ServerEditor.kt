package com.siulyn.kotolia.library

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.shared.SoftField
import kotlinx.coroutines.*
import com.siulyn.kotolia.shared.SoftAlert

@Composable
internal fun ServerEditor(initial: MediaServer, existing: Boolean, accounts: MediaAccounts, saved: (List<MediaServer>) -> Unit) {
    val kind = ServerKind.valueOf(initial.kind.uppercase())
    var name by remember { mutableStateOf(initial.name) }
    var address by remember { mutableStateOf(initial.address) }
    var user by remember { mutableStateOf(initial.user) }
    var secret by remember { mutableStateOf(initial.secret) }
    var failure by remember { mutableIntStateOf(0) }
    var fingerprint by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    fun connect(pin: String) {
        val server = MediaServer(initial.id, initial.kind, name.trim().ifEmpty { kind.label }, address.trim(), user, secret, pin)
        failure = 0
        fingerprint = ""
        busy = true
        scope.launch {
            try {
                RemoteMedia.list(server)
                accounts.save(server)
                saved(accounts.all())
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) {
                if (e is ServerFailure && e.code == "hostKey") fingerprint = e.pin
                else failure = serverError(e)
            } finally { busy = false }
        }
    }
    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(18.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)) {
        SoftField(address, { address = it }, Modifier.fillMaxWidth().testTag("server.address"),
            singleLine = true, enabled = !busy && !existing, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri),
            label = { Text(stringResource(R.string.nas_address)) }, placeholder = { Text(kind.example) })
        val hint = when {
            existing -> R.string.nas_edit_note
            kind == ServerKind.SMB -> R.string.nas_smb_hint
            kind == ServerKind.NFS -> R.string.nas_nfs_hint
            else -> null
        }
        if (hint != null) Text(stringResource(hint), style = MaterialTheme.typography.bodySmall)
        if (kind != ServerKind.NFS && kind != ServerKind.DLNA) {
            if (kind != ServerKind.PLEX) SoftField(user, { user = it }, Modifier.fillMaxWidth(), singleLine = true, enabled = !busy, label = { Text(stringResource(R.string.nas_user)) })
            SoftField(secret, { secret = it }, Modifier.fillMaxWidth(), singleLine = true, enabled = !busy,
                label = { Text(stringResource(if (kind == ServerKind.PLEX) R.string.nas_token else R.string.nas_password)) },
                visualTransformation = PasswordVisualTransformation(), keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password))
            if (address.startsWith("http://", true)) Text(stringResource(R.string.nas_http_hint), style = MaterialTheme.typography.bodySmall)
        }
        SoftField(name, { name = it }, Modifier.fillMaxWidth(), singleLine = true, enabled = !busy,
            label = { Text(stringResource(R.string.nas_name)) }, placeholder = { Text(kind.label) })
        if (failure != 0) Text(stringResource(failure), color = MaterialTheme.colorScheme.error)
        Button({ connect(initial.pin) }, Modifier.fillMaxWidth().heightIn(min = 52.dp).testTag("server.connect"),
            // Jellyfin and Emby have no guests, though an account may do without a password.
            enabled = !busy && address.isNotBlank() && (kind !in setOf(ServerKind.JELLYFIN, ServerKind.EMBY) || user.isNotBlank())) {
            if (busy) CircularProgressIndicator(Modifier.size(22.dp))
            else Text(stringResource(R.string.nas_connect))
        }
    }
    if (fingerprint.isNotEmpty()) SoftAlert({ fingerprint = "" }, title = { Text("SFTP") },
        text = { Text(stringResource(R.string.nas_pin) + "\n\n" + fingerprint) },
        confirmButton = { TextButton({ connect(fingerprint) }) { Text(stringResource(R.string.nas_trust)) } },
        dismissButton = { TextButton({ fingerprint = "" }) { Text(stringResource(R.string.nas_cancel)) } })
}
