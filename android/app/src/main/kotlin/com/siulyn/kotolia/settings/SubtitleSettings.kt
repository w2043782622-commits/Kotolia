package com.siulyn.kotolia.settings

import com.siulyn.kotolia.models.ModelHost
import com.siulyn.kotolia.core.CoreCommand
import com.siulyn.kotolia.core.Settings
import com.siulyn.kotolia.core.get
import com.siulyn.kotolia.core.set
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.edit
import com.siulyn.kotolia.R
import com.siulyn.kotolia.models.*
import com.siulyn.kotolia.shared.Confirm
import com.siulyn.kotolia.shared.Group
import com.siulyn.kotolia.shared.SwitchRow
import com.siulyn.kotolia.shared.sizeText
import androidx.compose.ui.platform.testTag

@Composable
private fun targets() = linkedMapOf(
    "zh-CN" to stringResource(R.string.chinese_simplified),
    "zh-TW" to stringResource(R.string.chinese_traditional),
    "ja" to stringResource(R.string.target_japanese),
    "en" to stringResource(R.string.target_english),
)

@Composable
private fun displayModes() = linkedMapOf(
    "bilingual" to stringResource(R.string.bilingual),
    "original" to stringResource(R.string.original),
    "translation" to stringResource(R.string.translation),
)

@Composable
internal fun subtitleSummary(store: ModelHost): String {
    ObserveSettings(store)
    val creation = stringResource(R.string.manual_generation)
    return if (store.translateOnOpen)
        stringResource(R.string.subtitle_target_summary, creation, targets()[store.target].orEmpty())
    else creation
}

@Composable
internal fun SubtitleSettings(store: ModelHost, open: (SettingsPage) -> Unit) {
    SettingsColumn {
        Group {
            if (store.supportsTranslation) {
                BooleanPreference(store, Settings.autoTranslate, R.string.translate_foreign_subtitles)
                Preference(store, stringResource(R.string.translate_to), Settings.target, targets())
            }
            Preference(
                store, stringResource(R.string.video_language), Settings.language,
                linkedMapOf(
                    "auto" to stringResource(R.string.detect_automatically),
                    "ja" to stringResource(R.string.japanese), "en" to stringResource(R.string.english),
                ),
            )
            SettingsFootnote(stringResource(
                if (store.supportsTranslation) R.string.auto_subtitle_hint else R.string.requires_64_bit
            ))
        }
        Group {
            SettingsLink(SettingsPage.Display, displayModes()[store.prefs[Settings.subtitleMode]], open = open)
            if (store.supportsTranslation) SettingsLink(SettingsPage.Translation, open = open)
            val cloud = store.cloud.profile?.takeIf { store.cloud.enabled }
            val services = when {
                cloud != null -> stringResource(R.string.recognition_cloud_translation, cloud.name)
                store.models.isEmpty() -> null
                store.supportsLocalTranslation -> stringResource(R.string.recognition_local_translation)
                else -> stringResource(R.string.recognition_only)
            }
            SettingsLink(SettingsPage.Models, services, open = open, title = R.string.recognition_translation_services)
        }
        VoiceprintStorage(store)
    }
}

private fun voiceSize(bytes: Long): String = when {
    bytes < 1000 -> "$bytes B"
    bytes < 1000000 -> "%.1f KB".format(bytes / 1000.0)
    else -> sizeText(bytes)
}

@Composable
private fun VoiceprintStorage(store: ModelHost) {
    var clearVoices by remember { mutableStateOf(false) }
    var usage by remember { mutableStateOf<Pair<Long, Long>?>(null) }
    var refresh by remember { mutableIntStateOf(0) }
    LaunchedEffect(store, refresh, !store.taskRunning) {
        if (!store.taskRunning) {
            try {
                val result = store.request(CoreCommand.Models.voiceprintUsage)
                usage = result.getLong("vectorBytes") to result.getLong("allocatedBytes")
            } catch (cancel: kotlinx.coroutines.CancellationException) {
                throw cancel
            } catch (_: Exception) {
                usage = null
            }
        }
    }
    Group {
        OverlapPreference(store)
        SettingsFootnote(stringResource(R.string.overlap_hint))
    }
    if ((usage?.first ?: 0L) > 0L) Group {
        TextButton(
            { clearVoices = true }, enabled = !store.taskRunning && usage?.first != 0L,
            colors = ButtonDefaults.textButtonColors(contentColor = MaterialTheme.colorScheme.error),
            modifier = Modifier.fillMaxWidth().padding(horizontal = 4.dp).testTag("speakers.clear"),
        ) {
            Text(stringResource(R.string.clear_voiceprints), Modifier.weight(1f))
            Text(usage?.let { voiceSize(it.first) } ?: "—", color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        usage?.let { SettingsFootnote(stringResource(R.string.voice_database_usage, voiceSize(it.second))) }
    }
    if (clearVoices) Confirm(
        stringResource(R.string.clear_voiceprints_title), stringResource(R.string.voiceprints_detail),
        stringResource(R.string.clear), { clearVoices = false },
    ) {
        store.launch {
            if (store.taskRunning) return@launch
            store.request(CoreCommand.Models.clearVoiceprints)
            refresh++
            store.note = store.message(R.string.voiceprints_removed)
        }
    }
}

@Composable
private fun OverlapPreference(store: ModelHost) {
    ObserveSettings(store)
    var offer by remember { mutableStateOf<ModelPlan?>(null) }
    SwitchRow(stringResource(R.string.default_overlap), store.splitOverlap) { enabled ->
        // Recognition models are offered with the first subtitles.
        val missing = store.models.filter { it.id in setOf(store.modelId("diarization"), store.modelId("separation")) }.missing
        when {
            !enabled || missing.isEmpty() -> store.setSplitOverlap(enabled)
            store.taskRunning -> store.note = store.message(R.string.wait_for_the_current_task_to_finish)
            else -> offer = ModelPlan.prepare(missing)
        }
    }
    val download = store.packDownload
    val plan = download?.let { store.modelPlan(it.id) }
    if (download != null && plan != null && plan.members.splitsOverlap)
        Box(Modifier.padding(16.dp)) { ModelProgress(store, download, plan) }
    offer?.let { pending ->
        Confirm(
            stringResource(R.string.overlap_download_title),
            stringResource(R.string.overlap_download_detail, sizeText(pending.remaining)),
            stringResource(R.string.download), { offer = null },
        ) {
            store.splitOverlapWhenReady(pending)
        }
    }
}

@Composable
internal fun DisplaySettings(store: ModelHost) {
    var mode by remember { mutableStateOf(store.prefs[Settings.subtitleMode]) }
    var font by remember { mutableIntStateOf(store.prefs[Settings.font].toIntOrNull() ?: 16) }
    SettingsColumn {
        Column(
            Modifier.fillMaxWidth().background(Color(0xFF16253E), RoundedCornerShape(20.dp)).padding(24.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            if (mode != "original") Text(stringResource(R.string.caption_preview), fontSize = font.sp,
                lineHeight = (font + 6).sp, color = Color.White, textAlign = TextAlign.Center)
            if (mode != "translation") Text(stringResource(R.string.caption_preview_source), fontSize = font.sp,
                lineHeight = (font + 6).sp, color = Color.White, textAlign = TextAlign.Center)
        }
        Group {
            ChoiceRow(stringResource(R.string.default_display), displayModes(), mode) { next ->
                mode = next
                store.prefs.edit { this[Settings.subtitleMode] = next }
            }
            if (mode == "original") SettingsFootnote(stringResource(R.string.original_mode_hint))
            ChoiceRow(
                stringResource(R.string.subtitle_size), linkedMapOf(
                    "16" to stringResource(R.string.standard), "20" to stringResource(R.string.large),
                    "24" to stringResource(R.string.extra_large),
                ), font.toString(),
            ) { next ->
                font = next.toInt()
                store.prefs.edit { this[Settings.font] = next }
            }
            BooleanPreference(store, Settings.follow, R.string.follow_the_current_subtitle)
        }
    }
}
