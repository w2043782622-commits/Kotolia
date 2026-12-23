package com.siulyn.kotolia.settings

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.testTagsAsResourceId
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.models.translationContext
import com.siulyn.kotolia.cloud.FLASH_NAME
import com.siulyn.kotolia.models.supportsLocalTranslation
import com.siulyn.kotolia.shared.Group
import com.siulyn.kotolia.shared.SoftAlert
import com.siulyn.kotolia.shared.SoftField
import com.siulyn.kotolia.shared.SoftProgress

@Composable
internal fun providerSummary(store: LibraryStore): String {
    val active = store.cloud.profile?.takeIf { store.cloud.enabled }
    return when {
        active != null -> stringResource(R.string.cloud_active_name, active.name)
        store.models.isNotEmpty() && !store.supportsLocalTranslation -> stringResource(R.string.original)
        else -> stringResource(R.string.local_translation)
    }
}

@Composable
internal fun CloudSettings(store: LibraryStore, id: String?, onID: (String?) -> Unit) {
    val scope = rememberCoroutineScope()
    val editor = remember(store) { CloudEditor(store, scope, id) }
    LaunchedEffect(editor.id) { onID(editor.id) }
    val active = editor.active
    val saved = editor.saved
    SettingsColumn {
        Group {
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(saved?.name ?: stringResource(R.string.add_cloud_model), style = MaterialTheme.typography.titleMedium)
                Text(stringResource(if (active) R.string.cloud_active_hint else R.string.cloud_inactive_hint),
                    style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                if (active) OutlinedButton(editor::disable, Modifier.testTag("cloud.disable")) {
                    Text(stringResource(if (store.supportsLocalTranslation) R.string.cloud_use_local else R.string.cloud_turn_off))
                }
            }
        }
        Group { CloudConnection(editor) }
        Group { CloudOptions(editor) }
        if (editor.error.isNotEmpty()) Text(editor.error, color = MaterialTheme.colorScheme.error)
        if (editor.busy) SoftProgress(Modifier.fillMaxWidth())
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
            Button(
                { editor.request(CloudAction.Enable) }, Modifier.fillMaxWidth().testTag("cloud.enable"),
                enabled = !editor.busy && (!active || editor.draft != saved || editor.entered.isNotBlank()),
            ) {
                Text(stringResource(if (active) R.string.cloud_save_changes else R.string.cloud_save_enable))
            }
            if (!active) TextButton(
                { editor.request(CloudAction.Save) }, Modifier.testTag("cloud.save"),
                enabled = !editor.busy && (editor.draft != saved || editor.entered.isNotBlank()),
            ) { Text(stringResource(R.string.cloud_save_only)) }
            if (saved != null) TextButton(
                { editor.request(CloudAction.Delete) }, Modifier.testTag("cloud.delete"), enabled = !editor.busy,
                colors = ButtonDefaults.textButtonColors(contentColor = MaterialTheme.colorScheme.error),
            ) { Text(stringResource(R.string.cloud_delete)) }
        }
    }
    if (editor.models.isNotEmpty()) SoftAlert(
        onDismissRequest = editor::dismiss,
        title = { Text(stringResource(R.string.cloud_model)) },
        text = {
            LazyColumn(Modifier.heightIn(max = 420.dp)) {
                items(editor.models) { name ->
                    Text(name, Modifier.fillMaxWidth().clickable { editor.selectModel(name) }.padding(vertical = 14.dp))
                }
            }
        },
        confirmButton = { TextButton(editor::dismiss) { Text(stringResource(R.string.close)) } },
    )
    editor.pending?.let { CloudConfirmation(editor, it, store.translationContext) }
}

@Composable
private fun CloudConnection(editor: CloudEditor) {
    val draft = editor.draft
    Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(stringResource(R.string.cloud_connection), style = MaterialTheme.typography.titleMedium)
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            FilterChip(draft.deepSeek, { editor.preset(true) }, { Text(FLASH_NAME) },
                Modifier.testTag("cloud.provider.flash"), enabled = !editor.busy)
            FilterChip(!draft.deepSeek, { editor.preset(false) }, { Text(stringResource(R.string.cloud_custom)) },
                Modifier.testTag("cloud.provider.custom"), enabled = !editor.busy)
        }
        if (draft.deepSeek) {
            Text(draft.address, style = MaterialTheme.typography.bodySmall)
            Text(draft.model, style = MaterialTheme.typography.bodySmall)
        } else {
            SoftField(draft.name, { editor.update(draft.copy(name = it)) },
                Modifier.fillMaxWidth().testTag("cloud.name"), label = { Text(stringResource(R.string.cloud_name)) },
                singleLine = true, enabled = !editor.busy)
            SoftField(draft.address, { editor.update(draft.copy(address = it)) },
                Modifier.fillMaxWidth().testTag("cloud.address"), label = { Text(stringResource(R.string.cloud_address)) },
                placeholder = { Text("https://example.com/v1") }, singleLine = true, enabled = !editor.busy,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri))
            SoftField(draft.model, { editor.update(draft.copy(model = it)) },
                Modifier.fillMaxWidth().testTag("cloud.model"), label = { Text(stringResource(R.string.cloud_model)) },
                singleLine = true, enabled = !editor.busy)
        }
        SoftField(
            editor.entered, editor::editKey, Modifier.fillMaxWidth().testTag("cloud.key"), singleLine = true,
            enabled = !editor.busy, label = { Text(stringResource(R.string.cloud_key)) },
            visualTransformation = PasswordVisualTransformation(),
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
            supportingText = {
                Text(stringResource(if (editor.savedKey) R.string.cloud_key_saved else R.string.cloud_key_hint))
            },
        )
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            OutlinedButton({ editor.request(CloudAction.Test) }, Modifier.testTag("cloud.test"),
                enabled = !editor.busy) { Text(stringResource(R.string.cloud_test)) }
            if (!draft.deepSeek) TextButton(
                { editor.request(CloudAction.ListModels) }, Modifier.testTag("cloud.models"), enabled = !editor.busy,
            ) { Text(stringResource(R.string.cloud_fetch_models)) }
        }
    }
}

@Composable
private fun CloudConfirmation(editor: CloudEditor, action: CloudAction, contextLines: Int) {
    val profile = editor.verified ?: editor.draft
    val (title, text, button) = when (action) {
        CloudAction.Enable -> Triple(
            R.string.cloud_consent_title, stringResource(R.string.cloud_consent, profile.address, contextLines),
            R.string.cloud_consent_button,
        )
        CloudAction.Test -> Triple(
            R.string.cloud_test, stringResource(R.string.cloud_test_hint, profile.address), R.string.cloud_test_button,
        )
        CloudAction.ListModels -> Triple(
            R.string.cloud_fetch_models, stringResource(R.string.cloud_models_hint, profile.address), R.string.cloud_fetch_models,
        )
        CloudAction.Delete -> Triple(R.string.cloud_delete, stringResource(R.string.cloud_delete_hint), R.string.delete)
        CloudAction.Save -> return
    }
    SoftAlert(
        onDismissRequest = editor::dismiss,
        title = { Text(stringResource(title)) },
        text = { Text(text, Modifier.verticalScroll(rememberScrollState())) },
        confirmButton = {
            TextButton(editor::confirm, Modifier.semantics { testTagsAsResourceId = true }.testTag("cloud.confirm")) {
                Text(stringResource(button))
            }
        },
        dismissButton = { TextButton(editor::dismiss) { Text(stringResource(R.string.cancel)) } },
    )
}
