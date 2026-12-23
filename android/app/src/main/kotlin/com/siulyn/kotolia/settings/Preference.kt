@file:OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)

package com.siulyn.kotolia.settings

import com.siulyn.kotolia.core.SettingsAccess
import android.content.SharedPreferences
import androidx.annotation.StringRes
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.selected as optionSelected
import androidx.compose.ui.unit.dp
import androidx.core.content.edit
import com.siulyn.kotolia.R
import com.siulyn.kotolia.core.Setting
import com.siulyn.kotolia.core.get
import com.siulyn.kotolia.core.set
import com.siulyn.kotolia.shared.SwitchRow
import com.siulyn.kotolia.shared.PopMenu
import com.siulyn.kotolia.shared.PopMenuItem

/** A second pane or a completed model download can update the same preference. */
@Composable
@NonRestartableComposable
internal fun ObserveSettings(store: SettingsAccess) {
    val scope = currentRecomposeScope
    DisposableEffect(store.prefs, scope) {
        val listener = SharedPreferences.OnSharedPreferenceChangeListener { _, _ -> scope.invalidate() }
        store.prefs.registerOnSharedPreferenceChangeListener(listener)
        onDispose { store.prefs.unregisterOnSharedPreferenceChangeListener(listener) }
    }
}

@Composable
internal fun BooleanPreference(store: SettingsAccess, setting: Setting<Boolean>, @StringRes label: Int) {
    var value by remember(setting.key) { mutableStateOf(store.prefs[setting]) }
    SwitchRow(stringResource(label), value) {
        value = it
        store.prefs.edit { this[setting] = it }
    }
}

@Composable
internal fun Preference(
    store: SettingsAccess,
    label: String,
    setting: Setting<String>,
    options: Map<String, String>,
    default: String = setting.default.takeIf { it in options } ?: options.keys.first(),
    onChange: () -> Unit = {},
) {
    var selected by remember {
        mutableStateOf(store.prefs[setting].takeIf { it in options } ?: default)
    }
    ChoiceRow(label, options, selected) { id ->
        selected = id
        store.prefs.edit { this[setting] = id }
        onChange()
    }
}

@Composable
internal fun ChoiceRow(label: String, options: Map<String, String>, selected: String, enabled: Boolean = true, choose: (String) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Row(
        Modifier.fillMaxWidth().clickable(enabled = enabled) { open = true }.padding(16.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        FlowRow(Modifier.weight(1f), horizontalArrangement = Arrangement.SpaceBetween) {
            Text(label, Modifier.padding(end = 12.dp))
            Text(options[selected].orEmpty(), color = MaterialTheme.colorScheme.primary)
        }
        Box {
            Icon(Icons.Rounded.UnfoldMore, null, Modifier.size(20.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
            PopMenu(open, { open = false }) {
                options.forEach { (id, name) ->
                    PopMenuItem(
                        text = { Text(name) },
                        modifier = Modifier.semantics { optionSelected = id == selected },
                        trailingIcon = {
                            if (selected == id) Icon(Icons.Rounded.Check, null, tint = MaterialTheme.colorScheme.primary)
                        },
                        onClick = {
                            open = false
                            if (id != selected) choose(id)
                        },
                    )
                }
            }
        }
    }
}
