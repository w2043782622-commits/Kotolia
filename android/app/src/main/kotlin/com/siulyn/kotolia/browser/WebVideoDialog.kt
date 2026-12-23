@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class, androidx.compose.foundation.layout.ExperimentalLayoutApi::class)

package com.siulyn.kotolia.browser

import android.content.ClipData
import android.content.ClipboardManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.util.Base64
import android.webkit.WebView
import androidx.compose.animation.AnimatedContent
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.library.sampled
import com.siulyn.kotolia.shared.clock
import kotlin.coroutines.resume
import kotlinx.coroutines.*
import org.json.JSONObject
import org.json.JSONTokener
import com.siulyn.kotolia.shared.PopMenu
import com.siulyn.kotolia.shared.PopMenuItem
import com.siulyn.kotolia.shared.SoftSheet

@Composable
internal fun WebVideoDialog(
    media: WebMedia,
    web: WebView,
    title: String,
    downloading: Set<String>,
    open: (link: String, play: Boolean) -> Unit,
    capture: () -> Unit,
    close: () -> Unit,
) {
    val context = LocalContext.current
    val info = media.info
    val metadata = info.list("videos").associateBy { it.s("url") }
    val subtitles = if (media.blocked) emptyList() else info.list("subtitles")
    val source = info.s("source").takeIf { it in media.links }
    val canCapture = !media.blocked && info.s("webSource").isNotEmpty()
    val other = media.links.filter { it != source && metadata[it]?.optBoolean("primary") == true }
    var expanded by remember { mutableStateOf(false) }
    var section by remember { mutableIntStateOf(R.string.web_video) }
    SoftSheet(onDismissRequest = close, containerColor = MaterialTheme.colorScheme.background,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            if (section != R.string.web_video) IconButton({ section = R.string.web_video }) {
                Icon(Icons.AutoMirrored.Rounded.ArrowBack, stringResource(R.string.back))
            }
            Text(stringResource(section), Modifier.weight(1f).padding(start = 8.dp), style = MaterialTheme.typography.titleLarge)
            IconButton(close) { Icon(Icons.Rounded.Close, stringResource(R.string.close)) }
        }
        AnimatedContent(section, label = "Resource section") { screen ->
            LazyColumn(Modifier.fillMaxWidth(), contentPadding = PaddingValues(16.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp)) {
                if (screen == R.string.web_video) {
                    if (media.blocked) item { Text(stringResource(R.string.protected_video)) }
                    else if (source != null || canCapture) item {
                        VideoCard(source, title, metadata, media, downloading, open) {
                            WebArtwork(web, info)
                        }
                        if (source == null && media.capture == null) {
                            Button(capture, Modifier.fillMaxWidth()) { Text(stringResource(R.string.web_full_download)) }
                        }
                    } else if (media.links.isEmpty()) item { Text(stringResource(R.string.no_video_link)) }
                    if (info.optBoolean("error")) item { Text(stringResource(R.string.script_failure)) }
                    if (other.isNotEmpty()) {
                        item {
                            ResourceRow(R.string.other_videos, Icons.Rounded.VideoLibrary, other.size, expanded) {
                                expanded = !expanded
                            }
                        }
                        if (expanded) items(other, key = { it }) { link ->
                            VideoCard(link, "", metadata, media, downloading, open)
                        }
                    }
                    val count = media.links.size + subtitles.size
                    if (count > 0) item {
                        ResourceRow(R.string.all_resources, Icons.Rounded.FolderOpen, count) { section = R.string.all_resources }
                    }
                } else {
                    if (subtitles.isNotEmpty()) item { Text(stringResource(R.string.web_subtitles)) }
                    items(subtitles) { track ->
                        val uri = Uri.parse(track.s("url"))
                        Row(verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
                            Text(listOf(track.s("language"), track.s("format").uppercase(), track.s("title"),
                                uri.host.orEmpty(), uri.lastPathSegment.orEmpty()).filter(String::isNotBlank).joinToString(" · "),
                                Modifier.weight(1f), maxLines = 2, overflow = TextOverflow.Ellipsis)
                            TextButton({
                                context.getSystemService(ClipboardManager::class.java)
                                    ?.setPrimaryClip(ClipData.newPlainText("URL", uri.toString()))
                            }) { Text(stringResource(R.string.copy)) }
                        }
                    }
                    if (media.links.isNotEmpty()) item { Text(stringResource(R.string.web_video)) }
                    items(media.links.sortedByDescending { it == source }) { link ->
                        val uri = Uri.parse(link)
                        val meta = metadata[link]
                        Text(
                            (if (link == source) stringResource(R.string.current_prefix) else "") +
                                listOfNotNull(meta?.s("quality"), meta?.s("title"), uri.host, uri.lastPathSegment).filter(String::isNotBlank).joinToString(" · "),
                            style = MaterialTheme.typography.labelMedium, maxLines = 2, overflow = TextOverflow.Ellipsis,
                        )
                        VideoActions(link, link in downloading, open)
                    }
                }
            }
        }
    }
}

@Composable
private fun ResourceRow(label: Int, icon: ImageVector, count: Int = 0, expanded: Boolean? = null, onClick: () -> Unit) {
    Surface(onClick, shape = MaterialTheme.shapes.medium) {
        Row(Modifier.fillMaxWidth().padding(16.dp), horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically) {
            Icon(icon, null, tint = MaterialTheme.colorScheme.primary)
            Text(stringResource(label), Modifier.weight(1f))
            if (count > 0) Text(count.toString(), color = MaterialTheme.colorScheme.onSurfaceVariant)
            Icon(when (expanded) {
                true -> Icons.Rounded.ExpandLess
                false -> Icons.Rounded.ExpandMore
                null -> Icons.Rounded.ChevronRight
            }, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@Composable
private fun VideoCard(
    source: String?, title: String, metadata: Map<String, JSONObject>, media: WebMedia, downloading: Set<String>,
    open: (String, Boolean) -> Unit, artwork: (@Composable () -> Unit)? = null,
) {
    val meta = metadata[source]
    val choices = media.links.filter { link ->
        val option = metadata[link]
        option?.optBoolean("alternative") == true && option.optInt("group") == meta?.optInt("group")
    }
    var selection by remember(source) { mutableStateOf<String?>(null) }
    val selected = selection?.takeIf { it in choices } ?: source
    val uri = selected?.let(Uri::parse)
    val duration = if (artwork != null) media.info.optLong("duration") else 0L
    Surface(shape = MaterialTheme.shapes.large) {
        Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                artwork?.invoke()
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    if (artwork != null) Text(stringResource(R.string.current_video), color = MaterialTheme.colorScheme.primary,
                        style = MaterialTheme.typography.labelMedium)
                    Text(meta?.s("title").orEmpty().ifBlank { title.ifBlank { uri?.lastPathSegment.orEmpty() } },
                        maxLines = 2, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.titleMedium)
                    val details = listOfNotNull(metadata[selected]?.s("format")?.uppercase(),
                        if (duration > 0) clock(duration) else null, uri?.host).filter(String::isNotBlank)
                    if (details.isNotEmpty()) Text(details.joinToString(" · "), maxLines = 1, overflow = TextOverflow.Ellipsis,
                        color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodySmall)
                }
            }
            if (selected != null && source != null) {
                if (choices.isNotEmpty()) {
                    var menu by remember { mutableStateOf(false) }
                    val fallback = stringResource(R.string.video_original)
                    fun quality(link: String) = metadata[link]?.s("quality").orEmpty().ifBlank { fallback }
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(stringResource(R.string.video_quality), Modifier.weight(1f))
                        Box {
                            TextButton({ menu = true }) {
                                Text(quality(selected))
                                Icon(Icons.Rounded.ArrowDropDown, null)
                            }
                            PopMenu(menu, { menu = false }) {
                                for (link in listOf(source) + choices) {
                                    PopMenuItem({ Text(quality(link)) }, { selection = link; menu = false })
                                }
                            }
                        }
                    }
                }
                VideoActions(selected, selected in downloading, open)
            }
        }
    }
}

@Composable
private fun VideoActions(link: String, downloading: Boolean, open: (String, Boolean) -> Unit) {
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val stacked = maxWidth < 300.dp * LocalDensity.current.fontScale
        FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(8.dp),
            maxItemsInEachRow = if (stacked) 1 else 2) {
            val button = Modifier.weight(1f).heightIn(min = 46.dp)
            val padding = PaddingValues(horizontal = 8.dp, vertical = 10.dp)
            if (Uri.parse(link).path?.endsWith(".flv", true) != true) {
                Button({ open(link, false) }, button, enabled = !downloading, contentPadding = padding) {
                    Icon(Icons.Rounded.Download, null, Modifier.size(18.dp))
                    Spacer(Modifier.width(6.dp))
                    Text(stringResource(if (downloading) R.string.model_downloading else R.string.download_video))
                }
            }
            FilledTonalButton({ open(link, true) }, button, contentPadding = padding) {
                Icon(Icons.Rounded.PlayArrow, null, Modifier.size(18.dp))
                Spacer(Modifier.width(6.dp))
                Text(stringResource(R.string.open_player))
            }
        }
    }
}

@Composable
private fun WebArtwork(web: WebView, info: JSONObject) {
    val key = info.s("webSource").takeIf { info.optBoolean("previewReady") }
    var cover by remember(key) { mutableStateOf<Bitmap?>(null) }
    LaunchedEffect(key) {
        if (key.isNullOrEmpty()) return@LaunchedEffect
        val raw = suspendCancellableCoroutine<String> { pending ->
            web.evaluateJavascript("document[Symbol.for('kotolia.webPlayer')]?.thumbnail?.()") {
                if (pending.isActive) pending.resume(it)
            }
        }
        if (raw.length !in 3..128002) return@LaunchedEffect
        cover = withContext(Dispatchers.Default) {
            runCatching {
                val bytes = Base64.decode(JSONTokener(raw).nextValue() as String, Base64.DEFAULT)
                sampled { BitmapFactory.decodeByteArray(bytes, 0, bytes.size, it) }
            }.getOrNull()
        }
    }
    Box(Modifier.size(104.dp, 70.dp).clip(MaterialTheme.shapes.small).background(MaterialTheme.colorScheme.primaryContainer),
        contentAlignment = Alignment.Center) {
        val bitmap = cover
        if (bitmap != null) Image(bitmap.asImageBitmap(), null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
        else Icon(Icons.Rounded.Movie, null, tint = MaterialTheme.colorScheme.primary)
    }
}
