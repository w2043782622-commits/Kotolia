package com.siulyn.kotolia.subtitles

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.models.captionSplit
import com.siulyn.kotolia.models.preferredStyle
import com.siulyn.kotolia.models.missing
import com.siulyn.kotolia.models.selectedModels
import com.siulyn.kotolia.models.downloadBytes
import com.siulyn.kotolia.shared.SwitchRow
import com.siulyn.kotolia.shared.sizeText
import java.util.Locale
import com.siulyn.kotolia.shared.SoftAlert
import com.siulyn.kotolia.shared.SoftField

internal val RowData.currentVersion: RowData?
    get() = list("versions").firstOrNull { it.s("id") == s("translation") }

@Composable
internal fun TranslationDialog(
    store: LibraryStore,
    mode: TranslationMode,
    row: RowData? = null,
    close: () -> Unit,
) {
    val current = store.studio.currentVersion
    val resume = store.cloud.paused(store.studio, store.target)
    var preserveEdits by remember { mutableStateOf(true) }
    var instructions by remember { mutableStateOf("") }
    val intent = TranslationIntent(
        mode, row?.getLong("id"), preserveEdits, instructions,
        includeAllLanguages = resume?.allLanguages == true && resume.cue == null,
    )
    val split = store.captionSplit(intent.foreignOnly)
    val resources = store.translationResources(intent, split)
    val missing = store.selectedModels(resources).missing
    val count = remember(store.studio, store.target, preserveEdits) {
        if (mode == TranslationMode.All)
            fullTranslationCount(store.studio.list("rows"), current?.s("target_lang") == store.target, preserveEdits)
        else 0
    }
    var style by remember { mutableStateOf(
        if (mode == TranslationMode.Continue) current?.s("prompt_style")?.ifBlank { null } ?: store.preferredStyle
        else store.preferredStyle
    ) }
    if (mode == TranslationMode.Continue && missing.isEmpty()) {
        LaunchedEffect(Unit) {
            close()
            store.infer(true, style = style, intent = intent)
        }
        return
    }
    val title = when (mode) {
        TranslationMode.Continue -> if (resources.needsOriginal) R.string.resume_subtitles else R.string.continue_translation
        TranslationMode.All -> R.string.retranslate_all
        TranslationMode.Line -> R.string.retranslate_line
    }
    SoftAlert(
        onDismissRequest = close,
        title = { Text(stringResource(title)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                val language = Locale.forLanguageTag(store.target).getDisplayName(LocalConfiguration.current.locales[0])
                Text(stringResource(R.string.translate_language, language), style = MaterialTheme.typography.titleSmall)
                store.cloud.profile?.takeIf { store.cloud.enabled }?.let {
                    val destination = if (mode == TranslationMode.All)
                        stringResource(R.string.cloud_full_cost, it.name, it.model, count)
                    else stringResource(R.string.cloud_destination, it.name)
                    Text(destination, style = MaterialTheme.typography.bodyMedium)
                }
                if (resume != null && mode != TranslationMode.All)
                    Text(stringResource(resume.issue.label), style = MaterialTheme.typography.bodySmall)
                when (mode) {
                    TranslationMode.Line -> {
                        Text(row!!.s("text"))
                        SoftField(instructions, { instructions = it }, Modifier.fillMaxWidth(),
                            label = { Text(stringResource(R.string.single_prompt)) }, maxLines = 5)
                        Text(stringResource(R.string.single_prompt_hint), style = MaterialTheme.typography.bodySmall)
                    }
                    TranslationMode.All -> {
                        Text(stringResource(R.string.retranslate_all_hint))
                        SwitchRow(stringResource(R.string.preserve_edits), preserveEdits) { preserveEdits = it }
                        if (count == 0) Text(stringResource(R.string.all_edits_preserved))
                    }
                    TranslationMode.Continue -> Text(stringResource(
                        when {
                            resources.needsOriginal -> R.string.resume_subtitles_hint
                            intent.includeAllLanguages -> R.string.cloud_continue_hint
                            else -> R.string.continue_translation_hint
                        }
                    ))
                }
                if (mode == TranslationMode.All)
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        for ((value, label) in listOf(
                            "natural" to R.string.natural, "literal" to R.string.literal, "compact" to R.string.concise,
                        )) FilterChip(value == style, { style = value }, { Text(stringResource(label)) })
                    }
                if (missing.isNotEmpty()) Text(stringResource(R.string.first_download_size, sizeText(missing.downloadBytes)))
            }
        },
        confirmButton = {
            TextButton({
                close()
                store.infer(true, style = style, intent = intent, split = split)
            }, enabled = store.canEditStudio && (mode != TranslationMode.All || count > 0)) {
                Text(stringResource(if (missing.isEmpty()) R.string.start else R.string.download_and_start))
            }
        },
        dismissButton = { TextButton(close) { Text(stringResource(R.string.cancel)) } },
    )
}
