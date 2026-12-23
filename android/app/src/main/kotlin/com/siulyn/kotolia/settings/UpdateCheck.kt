package com.siulyn.kotolia.settings

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.SystemUpdate
import androidx.compose.material.icons.automirrored.rounded.OpenInNew
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.shared.Group
import com.siulyn.kotolia.shared.KotoliaLogo
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import com.siulyn.kotolia.shared.SoftAlert

@Composable
internal fun AboutSettings(store: LibraryStore) {
    val context = LocalContext.current
    val installed = remember { context.packageManager.getPackageInfo(context.packageName, 0).versionName.orEmpty() }
    val scope = rememberCoroutineScope()
    var checking by remember { mutableStateOf(false) }
    var available by rememberSaveable { mutableStateOf<String?>(null) }

    fun checkRelease() {
        if (checking) return
        checking = true
        scope.launch {
            try {
                val release = withContext(Dispatchers.IO) { AndroidRelease.check(installed) }
                if (release != null) available = release.version
                else store.note = store.message(R.string.app_up_to_date)
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                store.note = store.message(R.string.app_update_failed)
            } finally {
                checking = false
            }
        }
    }

    fun openPage(url: String) {
        try {
            context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
        } catch (_: RuntimeException) {
            store.note = store.message(R.string.app_release_open_failed)
        }
    }

    SettingsColumn {
        Column(
            Modifier.fillMaxWidth().padding(vertical = 28.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            KotoliaLogo(Modifier.height(90.dp))
            Text("Kotolia", style = MaterialTheme.typography.headlineMedium)
            Text(stringResource(R.string.app_installed_version, installed.substringBefore('-')),
                style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Group {
            Row(
                Modifier.fillMaxWidth().clickable(enabled = !checking, onClick = ::checkRelease).padding(16.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                Icon(Icons.Rounded.SystemUpdate, null, tint = MaterialTheme.colorScheme.primary)
                Text(stringResource(if (checking) R.string.app_checking else R.string.app_check_update), Modifier.weight(1f))
                if (checking) CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
            }
            HorizontalDivider()
            Row(
                Modifier.fillMaxWidth().clickable { openPage("https://github.com/QRICHQ/Kotolia") }.padding(16.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                Icon(Icons.AutoMirrored.Rounded.OpenInNew, null, tint = MaterialTheme.colorScheme.primary)
                Text(stringResource(R.string.app_project))
            }
        }
    }
    available?.let { version ->
        SoftAlert(
            onDismissRequest = { available = null },
            title = { Text(stringResource(R.string.app_update_available, version)) },
            text = { Text(stringResource(R.string.app_update_detail, installed.substringBefore('-'))) },
            dismissButton = { TextButton({ available = null }) { Text(stringResource(R.string.cancel)) } },
            confirmButton = {
                TextButton({
                    available = null
                    openPage(AndroidRelease(version).page)
                }) { Text(stringResource(R.string.app_view_release)) }
            },
        )
    }
}
