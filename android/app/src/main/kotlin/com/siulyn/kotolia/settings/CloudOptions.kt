package com.siulyn.kotolia.settings

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.shared.SwitchRow
import com.siulyn.kotolia.shared.SoftField

@Composable
internal fun CloudOptions(editor: CloudEditor) {
    val current = editor.draft
    var expanded by remember { mutableStateOf(false) }
    Row(
        Modifier.fillMaxWidth().clickable { expanded = !expanded }.padding(16.dp).testTag("cloud.options"),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f)) {
            Text(stringResource(R.string.translation_options), style = MaterialTheme.typography.titleMedium)
            Text(stringResource(R.string.cloud_settings_summary, current.concurrency, current.retries),
                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Icon(if (expanded) Icons.Rounded.ExpandLess else Icons.Rounded.ExpandMore, null)
    }
    if (!expanded) return
    HorizontalDivider()
    ChoiceRow(stringResource(R.string.cloud_concurrency), numbers(1..8), current.concurrency.toString(), !editor.busy) {
        editor.update(current.copy(concurrency = it.toInt()))
    }
    ChoiceRow(stringResource(R.string.cloud_retries), numbers(0..4), current.retries.toString(), !editor.busy) {
        editor.update(current.copy(retries = it.toInt()))
    }
    SwitchRow(stringResource(R.string.cloud_thinking), current.thinking) {
        if (!editor.busy) editor.update(current.copy(thinking = it))
    }
    if (!current.deepSeek) SettingsFootnote(stringResource(R.string.cloud_thinking_hint))
    Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        SoftField(current.extra, { editor.update(current.copy(extra = it)) },
            Modifier.fillMaxWidth().testTag("cloud.extra"), enabled = !editor.busy, minLines = 2, maxLines = 6,
            label = { Text(stringResource(R.string.cloud_extra)) }, placeholder = { Text("{}") },
            supportingText = { Text(stringResource(R.string.cloud_extra_hint)) })
    }
}

private fun numbers(range: IntRange) = range.associate { it.toString() to it.toString() }
