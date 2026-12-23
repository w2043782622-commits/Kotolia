package com.siulyn.kotolia.browser

import com.siulyn.kotolia.core.LibraryAccess
import com.siulyn.kotolia.core.Settings
import com.siulyn.kotolia.core.get
import com.siulyn.kotolia.core.set
import androidx.core.content.edit
import android.net.Uri
import androidx.compose.foundation.Image
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.selection.selectable
import androidx.compose.ui.semantics.Role
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.shared.PopMenu
import com.siulyn.kotolia.shared.PopMenuItem
import com.siulyn.kotolia.shared.SoftAlert

internal enum class SearchEngine(val logo: Int, val prefix: String) {
    Bing(R.drawable.search_bing, "https://www.bing.com/search?q="),
    Google(R.drawable.search_google, "https://www.google.com/search?q="),
    Baidu(R.drawable.search_baidu, "https://www.baidu.com/s?wd="),
    Yandex(R.drawable.search_yandex, "https://yandex.com/search/?text="),
    DuckDuckGo(R.drawable.search_duckduckgo, "https://duckduckgo.com/?q=");

    @Composable fun label() = when (this) {
        Bing -> stringResource(R.string.bing_engine)
        Baidu -> stringResource(R.string.baidu_engine)
        else -> name
    }
}

// Never forward credentials, explicit schemes or malformed addresses to a search provider.
internal fun isSearchQuery(text: String): Boolean {
    if (text.isBlank() || text.contains('\\') || "://" in text || '@' in text || '\n' in text || '\r' in text ||
        Regex("^[a-zA-Z][a-zA-Z0-9+.-]*:").containsMatchIn(text)) return false
    val host = text.substringBefore('/').substringBefore('?').substringBefore('#').substringBefore(':')
    if (host.equals("localhost", true) || host.startsWith("[") || host.isEmpty()) return false
    if (text.any { it.isWhitespace() }) return host.any { it.isWhitespace() } || '.' !in host
    return '.' !in host && '/' !in text && ':' !in text
}

internal fun LibraryAccess.destination(input: String, engine: SearchEngine = defaultEngine()): String? {
    val text = input.trim()
    if (isSearchQuery(text)) return engine.prefix + Uri.encode(text)
    if (text.isEmpty() || text.any { it.isWhitespace() } || '\\' in text ||
        (':' in text && "://" !in text && !Regex("^(?:\\[[^]]+]|[^/:]+):[0-9]+(?:[/?#]|$)").containsMatchIn(text)
            && !text.startsWith("[") && ':' in text.substringBefore('/').substringBefore('?'))) return null
    return runCatching { address(text) }.getOrNull()
}

internal fun LibraryAccess.defaultEngine() = SearchEngine.entries.firstOrNull {
    it.name == prefs[Settings.searchEngine]
} ?: SearchEngine.Bing

@Composable
internal fun EngineMenu(engine: SearchEngine, select: (SearchEngine) -> Unit) {
    var expanded by remember { mutableStateOf(false) }
    Box {
        IconButton({ expanded = true }) {
            Image(painterResource(engine.logo), engine.label(), Modifier.size(24.dp))
        }
        PopMenu(expanded, { expanded = false }) {
            SearchEngine.entries.forEach { item ->
                PopMenuItem(text = { Text(item.label()) },
                    leadingIcon = { Image(painterResource(item.logo), null, Modifier.size(24.dp)) },
                    trailingIcon = { if (engine == item) Icon(Icons.Rounded.Check, null) },
                    onClick = { select(item); expanded = false })
            }
        }
    }
}

@Composable
internal fun EngineSetting(store: LibraryAccess) {
    var engine by remember { mutableStateOf(store.defaultEngine()) }
    var show by remember { mutableStateOf(false) }
    Row(Modifier.fillMaxWidth().clickable { show = true }.padding(16.dp),
        verticalAlignment = Alignment.CenterVertically) {
        Text(stringResource(R.string.default_engine), Modifier.weight(1f))
        Image(painterResource(engine.logo), null, Modifier.size(24.dp))
        Text(engine.label(), Modifier.padding(start = 8.dp))
    }
    if (show) SoftAlert(onDismissRequest = { show = false },
        title = { Text(stringResource(R.string.default_engine)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                SearchEngine.entries.forEach { item ->
                    Row(Modifier.fillMaxWidth().selectable(engine == item, role = Role.RadioButton) {
                        engine = item
                        store.prefs.edit { this[Settings.searchEngine] = item.name }
                        show = false
                    }.heightIn(min = 56.dp), verticalAlignment = Alignment.CenterVertically) {
                        Image(painterResource(item.logo), null, Modifier.size(28.dp))
                        Text(item.label(), Modifier.weight(1f).padding(horizontal = 16.dp))
                        if (engine == item) Icon(Icons.Rounded.Check, null, tint = MaterialTheme.colorScheme.primary)
                    }
                }
            }
        },
        confirmButton = { TextButton({ show = false }) { Text(stringResource(R.string.cancel)) } })
}
