package com.siulyn.kotolia.settings

import com.siulyn.kotolia.core.Settings
import com.siulyn.kotolia.core.get
import androidx.appcompat.app.AppCompatDelegate
import androidx.compose.runtime.Composable
import androidx.compose.ui.res.stringResource
import androidx.core.os.LocaleListCompat
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.shared.Group

@Composable
internal fun AppearanceSettings(store: LibraryStore) {
    SettingsColumn {
        Group {
            InterfaceLanguage()
            Preference(store, stringResource(R.string.appearance), Settings.theme, mapOf(
                "system" to stringResource(R.string.system), "light" to stringResource(R.string.light),
                "dark" to stringResource(R.string.dark),
            )) { store.appearance = store.prefs[Settings.theme] }
        }
    }
}

@Composable
private fun InterfaceLanguage() {
    // AndroidX uses the system app language on API 33+ and persists it on older releases.
    val locales = AppCompatDelegate.getApplicationLocales()
    val current = when (if (locales.isEmpty) null else locales[0]?.language) {
        "zh" -> "zh-Hans"
        "ja" -> "ja"
        "en" -> "en"
        else -> ""
    }
    ChoiceRow(
        label = stringResource(R.string.app_language),
        options = linkedMapOf(
            "" to stringResource(R.string.follow_system),
            "zh-Hans" to stringResource(R.string.language_chinese_native),
            "en" to "English",
            "ja" to stringResource(R.string.language_japanese_native),
        ),
        selected = current,
    ) { tag ->
        AppCompatDelegate.setApplicationLocales(LocaleListCompat.forLanguageTags(tag))
    }
}
