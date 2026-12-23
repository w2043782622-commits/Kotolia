package com.siulyn.kotolia.shared

import androidx.compose.ui.text.style.LineBreak
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.selection.toggleable
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.siulyn.kotolia.R

@Composable
internal fun KotoliaLogo(modifier: Modifier = Modifier) {
    Image(painterResource(R.drawable.kotolia_logo), contentDescription = null, modifier = modifier)
}

@Composable
internal fun PageHeader(title: String, action: (@Composable () -> Unit)? = null) {
    Row(
        Modifier.fillMaxWidth().padding(vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(title, Modifier.weight(1f), fontSize = 31.sp, fontWeight = FontWeight.Bold)
        action?.invoke()
    }
}

/** A shelf title. With an action it leads to everything on that shelf. */
@Composable
internal fun SectionHeader(title: String, modifier: Modifier = Modifier, action: (() -> Unit)? = null) {
    Row(modifier.fillMaxWidth().then(if (action == null) Modifier else Modifier.clickable(onClick = action))
        .padding(horizontal = 20.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(title, Modifier.weight(1f, false).semantics { heading() }, style = MaterialTheme.typography.titleLarge,
            maxLines = 1, overflow = TextOverflow.Ellipsis)
        if (action != null) Icon(Icons.Rounded.ChevronRight, null, Modifier.padding(start = 2.dp).size(22.dp),
            tint = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
internal fun Group(content: @Composable ColumnScope.() -> Unit) {
    Surface(Modifier.fillMaxWidth(), shape = MaterialTheme.shapes.large) {
        Column(content = content)
    }
}

/** What an empty page is for and how to fill it. */
@Composable
internal fun EmptyState(icon: ImageVector, title: String, hint: String, modifier: Modifier = Modifier) {
    val colors = MaterialTheme.colorScheme
    Column(modifier.fillMaxWidth().padding(horizontal = 32.dp, vertical = 72.dp),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Box(Modifier.padding(bottom = 10.dp).size(88.dp).background(colors.primary.copy(.1f), CircleShape), contentAlignment = Alignment.Center) {
            Icon(icon, null, Modifier.size(38.dp), tint = colors.primary)
        }
        Text(title, style = MaterialTheme.typography.titleMedium, textAlign = TextAlign.Center)
        Text(hint, color = colors.onSurfaceVariant, style = MaterialTheme.typography.bodyMedium.copy(lineBreak = LineBreak.Heading), textAlign = TextAlign.Center)
    }
}

@Composable
internal fun SwitchRow(label: String, checked: Boolean, onChange: (Boolean) -> Unit) {
    Row(
        Modifier.fillMaxWidth().heightIn(min = 48.dp)
            .toggleable(checked, role = Role.Switch, onValueChange = onChange)
            .padding(horizontal = 16.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text(label, Modifier.weight(1f))
        SoftSwitch(checked, onCheckedChange = null)
    }
}

@Composable
internal fun Confirm(
    title: String,
    subtitle: String,
    button: String,
    close: () -> Unit,
    action: () -> Unit,
) {
    SoftAlert(
        onDismissRequest = close,
        title = { Text(title) },
        text = { Text(subtitle) },
        dismissButton = { TextButton(onClick = close) { Text(stringResource(R.string.cancel)) } },
        confirmButton = {
            TextButton(
                onClick = {
                    close()
                    action()
                }
            ) {
                Text(button)
            }
        },
    )
}

internal fun sizeText(size: Long) =
    if (size > 1000000000) "%.2f GB".format(size / 1e9) else "%.1f MB".format(size / 1e6)
