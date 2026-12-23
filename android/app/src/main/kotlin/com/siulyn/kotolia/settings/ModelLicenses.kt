package com.siulyn.kotolia.settings

import com.siulyn.kotolia.core.LibraryAccess
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.OpenInNew
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.shared.Group

@Composable
internal fun ModelLicenses(store: LibraryAccess) {
    val browser = LocalUriHandler.current
    fun open(url: String) {
        try {
            browser.openUri(url)
        } catch (_: IllegalArgumentException) {
            store.note = store.message(R.string.license_link_unavailable)
        }
    }
    SettingsColumn {
        store.models.flatMap { it.notices }.forEach { notice ->
            Group {
                Row(
                    Modifier.fillMaxWidth().clickable { open(notice.s("url")) }.padding(16.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text(notice.s("title"), style = MaterialTheme.typography.titleMedium)
                        Text(notice.s("author"), style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    Icon(Icons.AutoMirrored.Rounded.OpenInNew, null, tint = MaterialTheme.colorScheme.primary)
                }
                HorizontalDivider(Modifier.padding(horizontal = 16.dp))
                FlowRow(Modifier.padding(horizontal = 4.dp)) {
                    notice.list("licenses").forEach { license ->
                        TextButton({ open(license.s("url")) }) { Text(license.s("name")) }
                    }
                }
            }
        }
        SettingsFootnote(stringResource(R.string.sepclean_notice))
    }
}
