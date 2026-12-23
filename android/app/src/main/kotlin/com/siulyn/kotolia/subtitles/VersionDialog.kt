package com.siulyn.kotolia.subtitles

import com.siulyn.kotolia.core.TranslationVersion
import com.siulyn.kotolia.core.SubtitleCommand
import androidx.annotation.StringRes
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.shared.Confirm
import com.siulyn.kotolia.shared.SoftAlert

@Composable
internal fun versionName(store: LibraryStore, version: TranslationVersion, number: Int): String {
    val name = version.name
    val label = store.coreLabel(name)
    val provider = when {
        version.cloud -> stringResource(R.string.cloud_translation)
        version.cpuFallback -> stringResource(R.string.fallback_suffix).trimStart(' ', '·')
        version.requestedBackend == "vulkan" -> "Vulkan GPU"
        version.requestedBackend == "opencl" -> "Adreno GPU"
        version.requestedBackend == "hexagon" -> "Hexagon NPU"
        version.requestedBackend == "cpu" && version.name != "Edited manually" -> "CPU"
        else -> ""
    }
    val context = if (version.contextLines > 0)
        stringResource(R.string.context_suffix, version.contextLines) else ""
    val prompt = if (version.customPrompt) stringResource(R.string.prompt_suffix) else ""
    return listOf(number.toString(), label, version.target, provider)
        .filter { it.isNotEmpty() }.joinToString(" · ") + context + prompt
}

@Composable
internal fun VersionDialog(store: LibraryStore, close: () -> Unit) {
    val view = store.subtitleSnapshot
    var removing by remember { mutableStateOf("") }
    if (removing.isNotEmpty()) {
        val translated = removing == "translation"
        Confirm(
            stringResource(if (translated) R.string.confirm_delete_translation else R.string.confirm_delete_version),
            stringResource(R.string.other_versions_will_be_kept), stringResource(R.string.delete), close,
        ) { store.applySubtitle(if (translated) SubtitleCommand.DeleteTranslation else SubtitleCommand.DeleteRun) }
        return
    }
    SoftAlert(
        onDismissRequest = close,
        title = { Text(stringResource(R.string.switch_version)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                val sources = subtitleSources(store)
                if (sources.isNotEmpty()) VersionHeading(R.string.subtitle_source)
                for (source in sources) VersionRow(source.name, source.selected) { store.choose(source); close() }
                val versions = view.version.translations
                if (versions.isNotEmpty()) VersionHeading(R.string.translation)
                versions.forEachIndexed { index, version ->
                    VersionRow(versionName(store, version, versions.size - index), version.id == view.version.translation) {
                        store.selectSubtitleVersion(view.version.run, version.id)
                        close()
                    }
                }
                if (view.timeline.rows.isEmpty()) return@Column
                HorizontalDivider(Modifier.padding(vertical = 8.dp))
                if (view.version.translation.isNotEmpty()) TextButton({ removing = "translation" }) {
                    Text(stringResource(R.string.delete_current_translation), style = MaterialTheme.typography.bodyLarge, color = MaterialTheme.colorScheme.error)
                }
                TextButton({ removing = "run" }) {
                    Text(stringResource(R.string.delete_subtitle_version), style = MaterialTheme.typography.bodyLarge, color = MaterialTheme.colorScheme.error)
                }
            }
        },
        confirmButton = { TextButton(close) { Text(stringResource(R.string.close)) } },
    )
}

@Composable
private fun VersionHeading(@StringRes title: Int) =
    Text(stringResource(title), Modifier.padding(start = 12.dp, top = 12.dp, bottom = 2.dp).semantics { heading() },
        color = LocalContentColor.current.copy(.6f), style = MaterialTheme.typography.labelLarge)

@Composable
private fun VersionRow(name: String, chosen: Boolean, choose: () -> Unit) {
    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).selectable(chosen, role = Role.RadioButton, onClick = choose)
        .heightIn(min = 48.dp).padding(horizontal = 12.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(name, Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge)
        if (chosen) Icon(Icons.Rounded.Check, null, Modifier.padding(start = 12.dp).size(20.dp), tint = MaterialTheme.colorScheme.primary)
    }
}
