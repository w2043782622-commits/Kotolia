package com.siulyn.kotolia.library

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.*
import com.siulyn.kotolia.shared.SheetHandle
import com.siulyn.kotolia.shared.clock
import com.siulyn.kotolia.shared.SoftProgress
import com.siulyn.kotolia.shared.SoftSheet

/** A title on a server, shown against its own poster. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun MovieInformation(store: LibraryStore, server: MediaServer, item: RowData, close: () -> Unit) {
    val existing = store.media.firstOrNull { it.s("url") == item.s("Source") }
    val duration = existing?.optLong("duration") ?: 0L
    val position = existing?.optLong("position") ?: 0L
    val resume = position in 1 until duration
    val image = rememberPoster(server, item.s("Poster"))
    val colors = MaterialTheme.colorScheme
    SoftSheet(close, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = colors.background, dragHandle = null) {
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState())) {
            Box(Modifier.fillMaxWidth().height(if (image != null) 316.dp else 168.dp)) {
                if (image != null) Image(image.asImageBitmap(), null, Modifier.matchParentSize().blur(30.dp),
                    contentScale = ContentScale.Crop, alpha = .72f)
                Box(Modifier.matchParentSize().background(Brush.verticalGradient(
                    listOf(colors.background.copy(.1f), colors.background.copy(.62f), colors.background))))
                SheetHandle(Modifier.align(Alignment.TopCenter).padding(top = 8.dp))
                Row(Modifier.align(Alignment.BottomStart).padding(horizontal = 20.dp), verticalAlignment = Alignment.Bottom,
                    horizontalArrangement = Arrangement.spacedBy(18.dp)) {
                    if (image != null) Image(image.asImageBitmap(), null, Modifier.width(146.dp)
                        .shadow(18.dp, RoundedCornerShape(14.dp)).clip(RoundedCornerShape(14.dp)), contentScale = ContentScale.FillWidth)
                    Column(Modifier.weight(1f).padding(bottom = 6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        Text(item.s("Title"), style = MaterialTheme.typography.headlineMedium, maxLines = 3, overflow = TextOverflow.Ellipsis)
                        if (item.titleDetail.isNotEmpty()) Text(item.titleDetail, color = colors.onSurfaceVariant)
                        Text(server.name, style = MaterialTheme.typography.bodySmall, color = colors.onSurfaceVariant)
                    }
                }
            }
            Column(Modifier.padding(20.dp).navigationBarsPadding(), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                if (resume) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    SoftProgress(progress = { position.toFloat() / duration }, Modifier.weight(1f),
                        color = colors.tertiary)
                    Text(stringResource(R.string.stage_left, clock(duration - position)), style = MaterialTheme.typography.labelMedium)
                }
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Button({ close(); store.openRemote(item, image) }, Modifier.weight(1f).heightIn(min = 54.dp), shape = CircleShape) {
                        Icon(Icons.Rounded.PlayArrow, null)
                        Spacer(Modifier.width(6.dp))
                        Text(stringResource(if (resume) R.string.stage_resume else R.string.play), style = MaterialTheme.typography.titleMedium)
                    }
                    if (existing?.s("kind") != "downloaded") FilledTonalIconButton(
                        { close(); store.openRemote(item, image, download = true) }, Modifier.size(54.dp)) {
                        Icon(Icons.Rounded.Download, stringResource(R.string.download))
                    }
                }
                if (item.s("Overview").isNotEmpty()) Text(item.s("Overview"), style = MaterialTheme.typography.bodyLarge)
            }
        }
    }
}
