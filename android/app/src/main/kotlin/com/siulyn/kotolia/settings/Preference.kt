@file:OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)

package com.siulyn.kotolia.settings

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
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.shared.SwitchRow

/** A second pane or a completed model download can update the same preference. */
@Composable
@NonRestartableComposable
internal fun ObserveSettings(store: LibraryStore) {
    val scope = currentRecomposeScope
    DisposableEffect(store.prefs, scope) {
        val listener = SharedPreferences.OnSharedPreferenceChangeListener { _, _ -> scope.invalidate() }
        store.prefs.registerOnSharedPreferenceChangeListener(listener)
        onDispose { store.prefs.unregisterOnSharedPreferenceChangeListener(listener) }
    }
}

@Composable
internal fun BooleanPreference(store: LibraryStore, key: String, @StringRes label: Int, default: Boolean = true) {
    var value by remember(key) { mutableStateOf(store.prefs.getBoolean(key, default)) }
    SwitchRow(stringResource(label), value) {
        value = it
        store.prefs.edit { putBoolean(key, it) }
    }
}

@Composable
internal fun Preference(
    store: LibraryStore,
    label: String,
    key: String,
    options: Map<String, String>,
    default: String = options.keys.first(),
    onChange: () -> Unit = {},
) {
    var selected by remember {
        mutableStateOf(store.prefs.getString(key, null)?.takeIf { it in options } ?: default)
    }
    ChoiceRow(label, options, selected) { id ->
        selected = id
        store.prefs.edit().putString(key, id).apply()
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
            DropdownMenu(open, { open = false }, shape = MaterialTheme.shapes.medium,
                containerColor = MaterialTheme.colorScheme.surface, shadowElevation = 10.dp) {
                options.forEach { (id, name) ->
                    DropdownMenuItem(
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
