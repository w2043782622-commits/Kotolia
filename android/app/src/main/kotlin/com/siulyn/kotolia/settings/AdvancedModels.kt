package com.siulyn.kotolia.settings

import com.siulyn.kotolia.models.ModelHost
import com.siulyn.kotolia.core.CoreCommand
import com.siulyn.kotolia.core.Settings
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.core.*
import com.siulyn.kotolia.models.*
import com.siulyn.kotolia.shared.Confirm
import com.siulyn.kotolia.shared.Group
import com.siulyn.kotolia.shared.sizeText

@Composable
internal fun AdvancedModels(store: ModelHost) {
    SettingsColumn {
        TranslationPerformance(store)
    }
}

@Composable
internal fun InstalledModels(store: ModelHost) {
    SettingsColumn {
        store.packDownload?.let { pending ->
            store.modelPlan(pending.id)?.let { plan ->
                Group { Box(Modifier.padding(16.dp)) { ModelProgress(store, pending, plan) } }
            }
        }
        if (store.models.none { it.ready }) {
            Text(stringResource(R.string.no_downloaded_models), color = MaterialTheme.colorScheme.onSurfaceVariant)
        } else ModelList(store)
    }
}

@Composable
private fun TranslationPerformance(store: ModelHost) {
    Group {
        Preference(store, stringResource(R.string.translation_hardware), Settings.translationBackend, store.translationDevices) {
            store.launch { store.request(CoreCommand.Models.releaseTranslation) }
        }
        SettingsFootnote(stringResource(
            if (store.translationDevices.size == 1) R.string.translation_runs_on_the_cpu else R.string.translation_hardware_hint
        ))
        val budgets = linkedMapOf("0" to stringResource(R.string.off))
        for (mib in listOf(16, 32, 64, 128, 256)) budgets[mib.toString()] = "$mib MiB"
        Preference(store, stringResource(R.string.prompt_cache_limit), Settings.prefixCacheMiB, budgets) {
            store.launch { store.request(CoreCommand.Models.releaseTranslation) }
        }
        SettingsFootnote(stringResource(R.string.prompt_cache_hint))
        Preference(store, stringResource(R.string.unload_idle_model), Settings.translationIdleMinutes, mapOf(
            "0" to stringResource(R.string.unload_immediately), "1" to stringResource(R.string.idle_one_minute),
            "5" to stringResource(R.string.idle_five_minutes), "10" to stringResource(R.string.idle_ten_minutes),
            "30" to stringResource(R.string.idle_thirty_minutes), "60" to stringResource(R.string.idle_sixty_minutes),
        )) { store.launch { store.request(CoreCommand.Models.translationIdle) } }
    }
}

@Composable
private fun ModelList(store: ModelHost) {
    val categories = linkedMapOf(
        "asr" to R.string.speech_recognition, "translation" to R.string.translation_category,
        "diarization" to R.string.speaker_category, "separation" to R.string.voice_separation,
        "vad" to R.string.voice_activity_detection,
    )
    var detailId by rememberSaveable { mutableStateOf<String?>(null) }
    val byCategory = store.models.filter { it.ready }.groupBy { it.category }
    for ((category, label) in categories) {
        val rows = byCategory[category] ?: continue
        Text(stringResource(label), color = MaterialTheme.colorScheme.primary, style = MaterialTheme.typography.titleSmall)
        Group {
            for (model in rows) {
                val id = model.id
                val selected = id == store.modelId(category) && !model.unavailable &&
                    (category != "translation" || !store.cloud.enabled)
                Row(
                    Modifier.fillMaxWidth().clickable(enabled = !store.taskRunning && store.packDownload == null) { detailId = id }.padding(16.dp),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column(Modifier.weight(1f)) {
                        Text(model.name, style = MaterialTheme.typography.titleSmall)
                        val size = stringResource(R.string.downloaded_prefix) + sizeText(model.installBytes)
                        Text(
                            if (model.unavailable) stringResource(R.string.requires_64_bit) else size,
                            style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    if (selected) Icon(Icons.Rounded.CheckCircle, stringResource(R.string.default_model),
                        tint = MaterialTheme.colorScheme.primary)
                    Icon(Icons.Rounded.DeleteOutline, stringResource(R.string.remove_model),
                        tint = MaterialTheme.colorScheme.error)
                }
            }
        }
    }
    store.models.firstOrNull { it.id == detailId && it.ready }?.let { model ->
        ModelDetail(store, model) { detailId = null }
    }
}

@Composable
private fun ModelDetail(store: ModelHost, model: ModelRecord, close: () -> Unit) {
    val active = model.id == store.modelId(model.category)
    Confirm(
        stringResource(R.string.remove_model_title, model.name),
        stringResource(if (active) R.string.remove_active_model_hint else R.string.remove_model_hint),
        stringResource(R.string.remove), close,
    ) {
        if (listOf(model).splitsOverlap) store.setSplitOverlap(false)
        store.change(CoreCommand.Models.remove(model.id))
    }
}
