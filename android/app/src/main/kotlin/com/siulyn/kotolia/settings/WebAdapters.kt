package com.siulyn.kotolia.settings

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.unit.dp
import androidx.core.content.edit
import com.siulyn.kotolia.R
import com.siulyn.kotolia.shared.FullDialog
import com.siulyn.kotolia.core.UserFailure
import com.siulyn.kotolia.core.checkForUser
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.codePrefix
import com.siulyn.kotolia.core.enabledPrefix
import com.siulyn.kotolia.shared.Confirm
import com.siulyn.kotolia.shared.Group
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import com.siulyn.kotolia.shared.SoftField
import com.siulyn.kotolia.shared.SoftSwitch

private const val header = "// @kotolia-host "
private val domain = Regex("""(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}""")
private fun validHost(host: String) = host.length <= 253 && domain.matches(host)

private enum class Source(@param:androidx.annotation.StringRes val title: Int) {
    Template(R.string.new_script), File(R.string.import_script), Installed(R.string.edit_script)
}

@Composable
internal fun WebAdapters(store: LibraryStore) {
    val prefs = store.prefs
    val context = LocalContext.current
    fun hosts() = prefs.all.keys.filter { it.startsWith(codePrefix) }.map { it.removePrefix(codePrefix) }.sorted()
    var list by remember { mutableStateOf(hosts()) }
    var pending by remember { mutableStateOf("") }
    var deleting by remember { mutableStateOf("") }
    val enabled = remember { mutableStateMapOf<String, Boolean>() }

    fun setEnabled(host: String, value: Boolean) {
        prefs.edit { putBoolean(enabledPrefix + host, value) }
        enabled[host] = value
    }
    var source by rememberSaveable { mutableStateOf<Source?>(null) }
    var originalHost by rememberSaveable { mutableStateOf("") }
    var originalCode by rememberSaveable { mutableStateOf("") }

    fun open(text: String, from: Source) {
        val line = text.lineSequence().first()
        val host = line.removePrefix(header).trim().lowercase()
        if (!line.startsWith(header) || !validHost(host)) {
            store.note = context.getString(R.string.script_header_hint)
            return
        }
        originalHost = if (from == Source.Template) "" else host
        originalCode = text.drop(line.length).removePrefix("\r").removePrefix("\n")
        source = from
    }

    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) store.launch {
            val text = withContext(Dispatchers.IO) {
                val bytes = ByteArray(65537)
                val size = context.contentResolver.openInputStream(uri)?.use {
                    var used = 0
                    while (used < bytes.size) {
                        val count = it.read(bytes, used, bytes.size - used)
                        if (count <= 0) break
                        used += count
                    }
                    used
                } ?: throw UserFailure(context.getString(R.string.unable_to_read_script))
                checkForUser(size in 1..65536) { context.getString(R.string.script_size_range) }
                bytes.decodeToString(0, size, throwOnInvalidSequence = true).removePrefix("\uFEFF")
            }
            open(text, Source.File)
        }
    }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(20.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        item {
            Group {
                Row(Modifier.fillMaxWidth().clickable {
                    val template = context.assets.open("example.js").bufferedReader().use { it.readText() }
                    open(template, Source.Template)
                }.padding(16.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Icon(Icons.Rounded.EditNote, null)
                    Text(stringResource(R.string.new_script))
                }
                Row(Modifier.fillMaxWidth().clickable { picker.launch(arrayOf("*/*")) }.padding(16.dp),
                    horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Icon(Icons.Rounded.FileOpen, null)
                    Text(stringResource(R.string.import_js))
                }
            }
            Text(stringResource(R.string.script_template_hint),
                Modifier.padding(10.dp), style = MaterialTheme.typography.bodySmall)
        }
        items(list, key = { it }) { host ->
            Group {
                Row(Modifier.padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                    Row(Modifier.weight(1f).clickable {
                        open(prefs.getString(codePrefix + host, "").orEmpty(), Source.Installed)
                    }.padding(horizontal = 8.dp, vertical = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(host, Modifier.weight(1f))
                        Icon(Icons.Rounded.Edit, stringResource(R.string.edit_script), Modifier.size(18.dp), tint = MaterialTheme.colorScheme.primary)
                    }
                    SoftSwitch(enabled[host] ?: prefs.getBoolean(enabledPrefix + host, false), {
                        if (it) pending = host
                        else setEnabled(host, false)
                    }, Modifier.semantics { contentDescription = host })
                    IconButton({ deleting = host }) { Icon(Icons.Rounded.DeleteOutline, stringResource(R.string.delete_script)) }
                }
            }
        }
    }
    if (pending.isNotEmpty()) {
        val host = pending
        Confirm(host, stringResource(R.string.script_trust_warning),
            stringResource(R.string.trust_and_enable), { pending = "" }) {
            setEnabled(host, true)
        }
    }
    if (deleting.isNotEmpty()) {
        val host = deleting
        Confirm(stringResource(R.string.confirm_delete_script), host, stringResource(R.string.delete), { deleting = "" }) {
            prefs.edit { remove(codePrefix + host).remove(enabledPrefix + host) }
            enabled.remove(host)
            list = hosts()
        }
    }
    source?.let { from ->
        ScriptEditor(from, originalHost, originalCode, list, { source = null }) { host, script ->
            prefs.edit { putString(codePrefix + host, script).putBoolean(enabledPrefix + host, false) }
            enabled[host] = false
            list = hosts()
            source = null
        }
    }
}

@Composable
private fun ScriptEditor(
    from: Source,
    originalHost: String,
    originalCode: String,
    hosts: List<String>,
    close: () -> Unit,
    save: (String, String) -> Unit,
) {
    var name by rememberSaveable { mutableStateOf(originalHost) }
    var code by rememberSaveable(stateSaver = TextFieldValue.Saver) { mutableStateOf(TextFieldValue(originalCode)) }
    var focused by remember { mutableStateOf(false) }
    var discard by remember { mutableStateOf(false) }
    var replace by remember { mutableStateOf(false) }
    val dirty = name != originalHost || code.text != originalCode
    val host = name.trim().lowercase()
    val script = header + host + "\n" + code.text
    val issue = when {
        !validHost(host) -> stringResource(R.string.invalid_domain)
        script.toByteArray().size > 65536 -> stringResource(R.string.script_size_limit)
        code.text.isBlank() -> stringResource(R.string.enter_javascript_code)
        else -> null
    }
    fun cancel() { if (dirty) discard = true else close() }

    FullDialog(::cancel) {
        Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
            Column(Modifier.safeDrawingPadding().padding(horizontal = 12.dp, vertical = 4.dp)) {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween) {
                    TextButton(::cancel) { Text(stringResource(R.string.cancel)) }
                    Text(stringResource(from.title), style = MaterialTheme.typography.titleMedium)
                    TextButton({
                        if (from != Source.Installed && host in hosts) replace = true
                        else save(host, script)
                    }, enabled = issue == null && (from != Source.Installed || dirty)) { Text(stringResource(R.string.save)) }
                }
                if (from == Source.Installed) Text(host, maxLines = 1)
                else SoftField(name, { name = it }, Modifier.fillMaxWidth(), singleLine = true,
                    label = { Text(stringResource(R.string.domain)) }, placeholder = { Text("video.example.com") },
                    keyboardOptions = KeyboardOptions(autoCorrectEnabled = false, keyboardType = KeyboardType.Uri))
                Text(issue ?: stringResource(R.string.script_disabled_hint), Modifier.padding(vertical = 6.dp),
                    color = if (issue != null && name.isNotEmpty()) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant,
                    style = MaterialTheme.typography.bodySmall)
                SoftField(code, { code = it },
                    Modifier.weight(1f).fillMaxWidth().onFocusChanged { focused = it.isFocused },
                    textStyle = MaterialTheme.typography.bodyMedium.copy(fontFamily = FontFamily.Monospace),
                    keyboardOptions = KeyboardOptions(autoCorrectEnabled = false),
                    label = { Text(stringResource(R.string.javascript_code)) })
                if (focused) Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState())) {
                    for (symbol in listOf("()", "[]", "{}", "\"\"", "=>", ";")) {
                        TextButton({
                            val start = code.selection.min
                            val text = code.text.replaceRange(start, code.selection.max, symbol)
                            code = TextFieldValue(text, TextRange(start + if (symbol == "=>") 2 else 1))
                        }, Modifier.width(50.dp), contentPadding = PaddingValues(0.dp)) { Text(symbol) }
                    }
                }
            }
        }
        if (discard) Confirm(stringResource(R.string.confirm_discard), stringResource(R.string.this_cannot_be_undone), stringResource(R.string.discard), { discard = false }, close)
        if (replace) Confirm(stringResource(R.string.replace_script_for, host), stringResource(R.string.replace_script_detail), stringResource(R.string.replace),
            { replace = false }) { save(host, script) }
    }
}
