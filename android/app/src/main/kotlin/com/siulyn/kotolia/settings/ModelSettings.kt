package com.siulyn.kotolia.settings

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.ui.platform.testTag
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.s
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.models.*
import com.siulyn.kotolia.shared.Group
import com.siulyn.kotolia.shared.sizeText
import com.siulyn.kotolia.shared.SoftAlert
import com.siulyn.kotolia.shared.SoftProgress

@Composable
internal fun resourcesSummary(store: LibraryStore): String {
    ObserveSettings(store)
    val missing = store.selectedModels(store.localResources()).downloadBytes
    val status = when {
        store.models.isEmpty() -> stringResource(R.string.preparing_model)
        store.packDownload?.verifying == true -> stringResource(R.string.verifying_model)
        store.downloadingPack -> stringResource(R.string.model_progress, ((store.packDownload?.fraction ?: 0.0) * 100).toInt())
        store.packDownload?.paused == true -> stringResource(R.string.download_paused)
        missing > 0 -> stringResource(R.string.resources_missing, sizeText(missing))
        else -> stringResource(R.string.resources_ready)
    }
    return providerSummary(store) + " · " + status
}

@Composable
internal fun ModelSettings(store: LibraryStore, open: (SettingsPage) -> Unit) {
    ObserveSettings(store)
    val resources = store.localResources()
    val current = ModelPlan.prepare(store.selectedModels(resources))
    val pending = store.packDownload
    val pendingPlan = pending?.let { store.modelPlan(it.id) }
    val installed = store.models.filter { it.optBoolean("ready") }.sumOf { it.installBytes }
    SettingsColumn {
        Group {
            Column(
                Modifier.fillMaxWidth().padding(18.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                if (pending == null) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        Icon(Icons.Rounded.ClosedCaption, null, tint = MaterialTheme.colorScheme.primary)
                        Text(stringResource(R.string.subtitle_kit), Modifier.weight(1f),
                            style = MaterialTheme.typography.titleMedium)
                        if (current.available && current.remaining == 0L)
                            Text(stringResource(R.string.kit_ready), color = MaterialTheme.colorScheme.primary,
                                style = MaterialTheme.typography.labelLarge)
                    }
                    Text(stringResource(when {
                        resources.speakers > 0 -> if (resources.needsTranslation) R.string.kit_bilingual else R.string.kit_original
                        resources.needsTranslation -> R.string.recognition_local_translation
                        else -> R.string.recognition_only
                    }),
                        color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodyMedium)
                }
                if (pending != null && pendingPlan != null) {
                    ModelProgress(store, pending, pendingPlan)
                } else if (!current.available) {
                    CircularProgressIndicator(Modifier.size(24.dp))
                } else if (current.remaining > 0) {
                    Text(stringResource(R.string.installation_space, sizeText(current.space)),
                        color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodySmall)
                    Button(
                        { store.acquireModels(current) },
                        Modifier.fillMaxWidth(),
                        enabled = store.busy.isEmpty(),
                    ) { Text(stringResource(R.string.kit_download, sizeText(current.remaining))) }
                }
            }
        }
        Group {
            val cloud = store.cloud.profile?.takeIf { store.cloud.enabled }
            val local = store.models.firstOrNull { it.s("id") == store.modelId("translation") }
            val selected = when {
                cloud != null -> stringResource(R.string.cloud_active_name, cloud.model)
                store.cloud.enabled || !store.supportsLocalTranslation || local == null -> providerSummary(store)
                local.optBoolean("ready") -> local.s("name").substringBefore(" (")
                pendingPlan?.members?.any { it.s("id") == local.s("id") } == true ->
                    stringResource(if (pending?.paused == true) R.string.paused else R.string.model_downloading)
                else -> stringResource(R.string.model_not_downloaded)
            }
            SettingsLink(SettingsPage.Translators, selected, open = open)
        }
        Group {
            SettingsLink(SettingsPage.Installed,
                if (installed > 0) sizeText(installed) else stringResource(R.string.no_downloaded_models), open = open)
            if (store.supportsLocalTranslation) {
                SettingsLink(SettingsPage.Advanced, stringResource(R.string.advanced_models_summary), open = open)
            }
            SettingsLink(SettingsPage.ModelLicenses, open = open)
        }
    }
}

@Composable
internal fun ModelProgress(store: LibraryStore, download: PackDownload, plan: ModelPlan) {
    val status = when {
        download.verifying -> stringResource(R.string.verifying_model)
        download.paused -> stringResource(R.string.download_paused)
        else -> store.busy
    }
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(status, maxLines = 2, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodyMedium)
        if (plan.key.startsWith("select:")) Text(plan.members.single().s("name"))
        if (download.total > 0) {
            SoftProgress(progress = { download.fraction.toFloat() }, modifier = Modifier.fillMaxWidth())
            Text("${(download.fraction * 100).toInt()}% · ${sizeText(download.bytes)} / ${sizeText(download.total)}",
                style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        if (download.paused) FilledTonalButton(
            { store.acquireModels(plan) }, enabled = store.busy.isEmpty(),
        ) { Text(stringResource(R.string.resume)) }
        else if (!download.verifying) FilledTonalButton({ store.cancel() }) {
            Text(stringResource(R.string.pause))
        }
    }
}

@Composable
internal fun TranslationModels(store: LibraryStore, edit: (String?) -> Unit) {
    ObserveSettings(store)
    SettingsColumn {
        store.packDownload?.let { pending ->
            store.modelPlan(pending.id)?.let { plan ->
                Group { Box(Modifier.padding(16.dp)) { ModelProgress(store, pending, plan) } }
            }
        }
        CloudModels(store, edit)
        if (store.supportsLocalTranslation) LocalTranslators(store)
    }
}

@Composable
private fun CloudModels(store: LibraryStore, edit: (String?) -> Unit) {
    Text(stringResource(R.string.cloud_models), style = MaterialTheme.typography.titleSmall,
        color = MaterialTheme.colorScheme.primary)
    Group {
        for ((id, profile) in store.cloud.profiles) {
            val active = store.cloud.enabled && id == store.cloud.selectedId
            Row(Modifier.fillMaxWidth().clickable { edit(id) }.padding(16.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Icon(Icons.Rounded.Cloud, null)
                Column(Modifier.weight(1f)) {
                    Text(profile.name, style = MaterialTheme.typography.titleMedium)
                    Text(profile.model, style = MaterialTheme.typography.bodySmall, maxLines = 2,
                        overflow = TextOverflow.Ellipsis, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                if (active) InUse()
                Icon(Icons.Rounded.ChevronRight, null)
            }
        }
        Row(Modifier.fillMaxWidth().clickable { edit(null) }.testTag("resources.addCloud").padding(16.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Icon(Icons.Rounded.Add, null, tint = MaterialTheme.colorScheme.primary)
            Text(stringResource(R.string.add_cloud_model), color = MaterialTheme.colorScheme.primary)
        }
    }
}

@Composable
private fun InUse() {
    Icon(Icons.Rounded.CheckCircle, stringResource(R.string.pack_active), tint = MaterialTheme.colorScheme.primary)
}

@Composable
private fun LocalTranslators(store: LibraryStore) {
    var pending by remember { mutableStateOf<RowData?>(null) }
    val canSelect = store.busy.isEmpty() && store.packDownload == null
    Text(stringResource(R.string.local_translation), style = MaterialTheme.typography.titleSmall,
        color = MaterialTheme.colorScheme.primary)
    Group {
        val models = store.models.filter { it.s("category") == "translation" && !it.optBoolean("unavailable") }
        for ((index, model) in models.withIndex()) {
            val ready = model.optBoolean("ready")
            val active = !store.cloud.enabled && model.s("id") == store.modelId("translation")
            val plan = ModelPlan.select(model)
            val badge = when (model.s("id")) {
                "hy-mt3-1.8b-q4_k_m" -> R.string.translator_recommended
                "qwen3.5-0.8b-q4_k_m" -> R.string.pack_light
                else -> R.string.translator_memory
            }
            if (index > 0) HorizontalDivider(Modifier.padding(start = 16.dp))
            Row(Modifier.fillMaxWidth().clickable(enabled = canSelect && !(active && ready)) {
                if (ready) store.acquireModels(plan) else pending = model
            }.testTag("translator." + model.s("id")).padding(horizontal = 16.dp, vertical = 13.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Column(Modifier.weight(1f)) {
                    Text(model.s("name").substringBefore(" ("), style = MaterialTheme.typography.titleMedium)
                    val size = if (ready) stringResource(R.string.downloaded_prefix) + sizeText(model.installBytes)
                        else sizeText(plan.remaining)
                    Text(stringResource(badge) + " · " + size, style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                if (active && ready) InUse()
                else Text(stringResource(if (ready) R.string.use_model else R.string.download),
                    color = if (canSelect) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
    pending?.let { model ->
        val plan = ModelPlan.select(model)
        SoftAlert(
            onDismissRequest = { pending = null },
            title = { Text(model.s("name")) },
            text = { Text(stringResource(R.string.download_switch_hint, sizeText(plan.space))) },
            confirmButton = { TextButton({
                pending = null
                store.acquireModels(plan)
            }, enabled = canSelect) { Text(stringResource(R.string.pack_download, sizeText(plan.remaining))) } },
            dismissButton = { TextButton({ pending = null }) { Text(stringResource(R.string.cancel)) } },
        )
    }
}
