package com.siulyn.kotolia.settings

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.core.content.edit
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.shared.Confirm
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import java.util.UUID
import com.siulyn.kotolia.shared.SoftField
import com.siulyn.kotolia.shared.SoftSwitch

private const val limit = 1024 * 1024
private const val prefix = "userscript.source."
private const val enabled = "userscript.enabled."
private val header = Regex("""(?ms)^\s*//\s*==UserScript==\s*$(.*?)^\s*//\s*==/UserScript==\s*$""")
private fun titleOf(text: String): String? {
    val body = header.find(text)?.groupValues?.get(1) ?: return null
    if (!Regex("""(?m)^\s*//\s*@(match|include)[ \t]+\S""").containsMatchIn(body)) return null
    return Regex("""(?m)^\s*//\s*@name[ \t]+(.+)$""").find(body)?.groupValues?.get(1)?.trim()?.takeIf { it.isNotEmpty() }
}

internal suspend fun LibraryStore.userScriptSource(): String? = withContext(Dispatchers.IO) {
    val sources = prefs.all.keys.filter { it.startsWith(prefix) && prefs.getBoolean(enabled + it.removePrefix(prefix), false) }
        .sorted().mapNotNull { prefs.getString(it, null) }
    if (sources.isEmpty()) return@withContext null
    val loader = app.assets.open("userscripts.js").bufferedReader().use { it.readText() }
    "$loader(${JSONArray(sources)})"
}

@Composable
internal fun UserScripts(store: LibraryStore) {
    val prefs = store.prefs
    fun installed() = prefs.all.keys.filter { it.startsWith(prefix) }.map { it.removePrefix(prefix) }.sorted()
    var keys by remember { mutableStateOf(installed()) }
    var draft by remember { mutableStateOf<String?>(null) }
    var text by remember { mutableStateOf("") }
    var issue by remember { mutableStateOf(false) }
    var trust by remember { mutableStateOf<String?>(null) }
    var delete by remember { mutableStateOf<String?>(null) }
    val context = LocalContext.current
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) store.launch {
            val content = withContext(Dispatchers.IO) {
                runCatching {
                    context.contentResolver.openInputStream(uri)!!.use { input ->
                        val bytes = ByteArray(limit + 1)
                        var n = 0
                        while (n < bytes.size) {
                            val count = input.read(bytes,n,bytes.size - n)
                            if (count <= 0) break
                            n += count
                        }
                        require(n in 1..limit)
                        bytes.decodeToString(0,n,throwOnInvalidSequence=true).removePrefix("\uFEFF")
                    }
                }.getOrNull()
            }
            if (content == null) store.note = store.message(R.string.user_script_error)
            else { text = content; issue = false; draft = UUID.randomUUID().toString() }
        }
    }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(16.dp)) {
        item {
            Text(stringResource(R.string.user_script_hint))
            Row {
                TextButton({ picker.launch(arrayOf("*/*")) }) { Text(stringResource(R.string.import_js)) }
                TextButton({ text = ""; issue = false; draft = UUID.randomUUID().toString() }) {
                    Text(stringResource(R.string.new_script))
                }
            }
            Text(stringResource(R.string.user_script_notice), style = MaterialTheme.typography.bodySmall)
        }
        items(keys,key = { it }) { id ->
            var on by remember(id, trust, draft) { mutableStateOf(prefs.getBoolean(enabled + id, false)) }
            Row(verticalAlignment = Alignment.CenterVertically) {
                val code = prefs.getString(prefix + id,"").orEmpty()
                val label = remember(code) { titleOf(code).orEmpty() }
                TextButton({ issue = false; text = code; draft = id }, Modifier.weight(1f)) {
                    Text(label, maxLines = 2)
                }
                SoftSwitch(on, {
                    if (it) trust = id else { prefs.edit { putBoolean(enabled + id,false) }; on = false }
                }, modifier = Modifier.semantics { contentDescription = label })
                TextButton({ delete = id }) { Text(stringResource(R.string.delete)) }
            }
        }
    }
    draft?.let { id ->
        Dialog(onDismissRequest = { draft = null }) {
            Surface(shape = MaterialTheme.shapes.large) {
                Column(Modifier.fillMaxWidth().heightIn(max = 620.dp).padding(16.dp)) {
                    Text(stringResource(R.string.user_scripts),style = MaterialTheme.typography.titleLarge)
                    SoftField(text,{ text = it; issue = false },Modifier.weight(1f).fillMaxWidth(),
                        textStyle = MaterialTheme.typography.bodySmall.copy(fontFamily = FontFamily.Monospace),
                        label = { Text(stringResource(R.string.javascript_code)) })
                    if (issue) Text(stringResource(R.string.user_script_error),color = MaterialTheme.colorScheme.error)
                    Row {
                        TextButton({ draft = null }) { Text(stringResource(R.string.cancel)) }
                        TextButton({
                            if (text.toByteArray().size > limit || titleOf(text) == null) issue = true
                            else {
                                prefs.edit { putBoolean(enabled + id,false); putString(prefix + id,text) }
                                keys = installed()
                                draft = null
                            }
                        }) { Text(stringResource(R.string.save)) }
                    }
                }
            }
        }
    }
    trust?.let { id ->
        Confirm(titleOf(prefs.getString(prefix+id,"").orEmpty()).orEmpty(), stringResource(R.string.script_trust_warning),
            stringResource(R.string.trust_and_enable), { trust = null }) { prefs.edit { putBoolean(enabled + id,true) } }
    }
    delete?.let { id ->
        Confirm(stringResource(R.string.confirm_delete_script),titleOf(prefs.getString(prefix+id,"").orEmpty()).orEmpty(),
            stringResource(R.string.delete), { delete = null }) {
            prefs.edit { remove(prefix + id); remove(enabled + id) }
            keys = installed()
        }
    }
}
