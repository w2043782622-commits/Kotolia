package com.siulyn.kotolia.settings

import com.siulyn.kotolia.models.ModelHost
import com.siulyn.kotolia.core.Settings
import com.siulyn.kotolia.core.get
import com.siulyn.kotolia.core.set
import com.siulyn.kotolia.core.remove
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.core.content.edit
import com.siulyn.kotolia.R
import com.siulyn.kotolia.models.translationContext
import androidx.compose.ui.platform.testTag
import com.siulyn.kotolia.shared.Group
import com.siulyn.kotolia.shared.SwitchRow
import com.siulyn.kotolia.shared.SoftField

@Composable
private fun TranslationPrompt(store: ModelHost) {
    val prefs = store.prefs
    val preset = store.state.faithfulPrompt
    var enabled by remember { mutableStateOf(prefs[Settings.promptEnabled]) }
    var saved by remember { mutableStateOf(prefs[Settings.translationPrompt]) }
    SwitchRow(stringResource(R.string.custom_translation_prompt), enabled) {
        enabled = it
        prefs.edit { this[Settings.promptEnabled] = it }
    }
    if (enabled) {
        val prompt = saved ?: preset
        Column(Modifier.padding(horizontal = 16.dp)) {
            SoftField(
                value = prompt,
                onValueChange = {
                    if (it.toByteArray().size <= 1024 && !it.contains(0.toChar())) {
                        saved = it
                        prefs.edit { this[Settings.translationPrompt] = it }
                    }
                },
                modifier = Modifier.fillMaxWidth().testTag("translation.prompt"),
                label = { Text(stringResource(R.string.translation_instructions)) },
                minLines = 2,
                maxLines = 6,
                supportingText = { Text(stringResource(R.string.prompt_byte_count, prompt.toByteArray().size)) },
            )
            TextButton({
                saved = null
                prefs.edit { remove(Settings.translationPrompt) }
            }, enabled = prompt != preset) { Text(stringResource(R.string.restore_faithful_translation)) }
            Text(
                stringResource(R.string.translation_prompt_hint),
                style = MaterialTheme.typography.bodySmall,
            )
        }
    }
}

@Composable
internal fun TranslationSettings(store: ModelHost) {
    SettingsColumn {
        Group {
            Preference(
                store, stringResource(R.string.translation_style), Settings.style,
                linkedMapOf(
                    "natural" to stringResource(R.string.natural),
                    "literal" to stringResource(R.string.literal),
                    "compact" to stringResource(R.string.concise),
                ),
            )
            Preference(
                store, stringResource(R.string.previous_lines), Settings.contextLines,
                (0..20).associate { it.toString() to if (it == 0) stringResource(R.string.off) else it.toString() },
                store.translationContext.toString(),
            )
            SettingsFootnote(stringResource(R.string.shared_translation_hint))
        }
        Group { TranslationPrompt(store) }
    }
}
