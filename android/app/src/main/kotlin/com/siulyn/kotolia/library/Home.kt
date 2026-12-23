package com.siulyn.kotolia.library

import androidx.compose.foundation.*
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.shared.KotoliaLogo
import com.siulyn.kotolia.shared.pressScale

/** An empty library offers the three ways to start watching. */
@Composable
internal fun Welcome(open: () -> Unit, connect: () -> Unit, explore: () -> Unit) {
    Box(Modifier.fillMaxWidth().padding(20.dp), contentAlignment = Alignment.Center) {
        Column(Modifier.widthIn(max = 480.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            KotoliaLogo(Modifier.padding(top = 12.dp).height(148.dp).align(Alignment.CenterHorizontally))
            Text(stringResource(R.string.welcome_title), Modifier.padding(vertical = 8.dp).align(Alignment.CenterHorizontally),
                style = MaterialTheme.typography.headlineMedium)
            Choice(Icons.Rounded.VideoFile, R.string.welcome_device, R.string.welcome_device_hint, true, open)
            Choice(Icons.Rounded.Dns, R.string.welcome_server, R.string.welcome_server_hint, false, connect)
            Choice(Icons.Rounded.Public, R.string.welcome_web, R.string.welcome_web_hint, false, explore)
        }
    }
}

@Composable
private fun Choice(icon: ImageVector, title: Int, hint: Int, primary: Boolean, click: () -> Unit) {
    val colors = MaterialTheme.colorScheme
    val press = remember { MutableInteractionSource() }
    val fill = when {
        primary -> colors.primary
        colors.background.luminance() < .5f -> colors.onBackground.copy(.09f)
        else -> colors.surface
    }
    val ink = if (primary) colors.onPrimary else colors.onSurface
    Row(Modifier.fillMaxWidth().pressScale(press).background(fill, RoundedCornerShape(22.dp))
        .clickable(press, null, role = Role.Button, onClick = click).padding(horizontal = 18.dp, vertical = 16.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
        Icon(icon, null, Modifier.size(28.dp), tint = if (primary) ink else colors.primary)
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(stringResource(title), color = ink, style = MaterialTheme.typography.titleMedium)
            Text(stringResource(hint), color = ink.copy(.74f), style = MaterialTheme.typography.bodySmall)
        }
    }
}
