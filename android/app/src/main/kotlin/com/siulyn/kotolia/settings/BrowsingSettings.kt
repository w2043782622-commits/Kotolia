package com.siulyn.kotolia.settings

import com.siulyn.kotolia.core.CoreCommand
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.shared.Confirm
import com.siulyn.kotolia.shared.Group
import com.siulyn.kotolia.shared.SoftSwitch

@Composable
internal fun BrowsingSettings(store: LibraryStore, userscripts: () -> Unit, adapters: () -> Unit) {
    var confirming by remember { mutableStateOf(false) }
    Column(Modifier.verticalScroll(rememberScrollState()).padding(20.dp)) {
        Group {
            com.siulyn.kotolia.browser.EngineSetting(store)
            Row(Modifier.fillMaxWidth().clickable { store.tabs.displayTabs(!store.tabs.showOnHome) }
                .padding(horizontal = 16.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(stringResource(R.string.explore_tabs), Modifier.weight(1f))
                SoftSwitch(store.tabs.showOnHome, store.tabs::displayTabs)
            }
            Row(Modifier.fillMaxWidth().clickable(onClick = adapters).padding(16.dp),
                verticalAlignment = Alignment.CenterVertically) {
                Text(stringResource(R.string.web_video_scripts), Modifier.weight(1f))
                Icon(Icons.Rounded.ChevronRight, null)
            }
            Row(Modifier.fillMaxWidth().clickable(onClick = userscripts).padding(16.dp),
                verticalAlignment = Alignment.CenterVertically) {
                Text(stringResource(R.string.user_scripts), Modifier.weight(1f))
                Icon(Icons.Rounded.ChevronRight, null)
            }
            TextButton({ confirming = true }, enabled = store.state.history.isNotEmpty()) {
                Text(stringResource(R.string.clear_history))
            }
        }
    }
    if (confirming) {
        Confirm(stringResource(R.string.confirm_clear_history), stringResource(R.string.your_bookmarks_will_be_kept), stringResource(R.string.clear), { confirming = false }) {
            store.change(CoreCommand.History.clearVisits)
            store.note = store.message(R.string.browsing_history_cleared)
        }
    }
}
