package com.siulyn.kotolia.subtitles

import android.content.ClipData
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.MoreHoriz
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.ClipEntry
import androidx.compose.ui.platform.LocalClipboard
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.LineBreak
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.models.supportsTranslation
import com.siulyn.kotolia.shared.clock
import kotlinx.coroutines.launch
import com.siulyn.kotolia.shared.PopMenu
import com.siulyn.kotolia.shared.PopMenuItem

private val voices = listOf(Color(0xFF8CCBFF), Color(0xFFFFB4A2), Color(0xFFB9E3B0), Color(0xFFE2C4FF))

/** One line of the script. The spoken one steps forward into the light, the rest wait in the dark. */
@Composable
internal fun CueRow(
    store: LibraryStore, row: RowData, offset: Long, current: Boolean, canSeek: Boolean,
    mode: String, words: CueText, named: Boolean, browsing: Boolean, modifier: Modifier = Modifier,
    seek: (Long) -> Unit, onMenu: (Boolean) -> Unit, action: (Int) -> Unit,
) {
    val timeMs = (row.optLong("start") + offset).coerceAtLeast(0)
    val time = clock(timeMs)
    val speaker = store.coreLabel(row.s("speaker"))
    val translated = row.s("translation")
    val source = row.s("text")
    val lead = if (mode == "original") words.original.ifBlank { words.lead } else words.lead
    val second = if (mode == "original" || mode == "translation") "" else words.original
    // Plain subtitles often hold a whole sentence or two, and those read better a little smaller.
    val long = lead.sumOf { if (it.code > 0x2E7F) 2L else 1L } > 64
    val light by animateFloatAsState(if (current) 1f else 0f, spring(.86f, 170f), label = "Spoken")
    val rest = if (browsing) .8f else .52f
    val dim by animateFloatAsState(rest, label = "Resting")
    var menu by remember { mutableStateOf(false) }
    fun show(open: Boolean) { menu = open; onMenu(open) }
    Row(modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).combinedClickable(
        onClickLabel = if (canSeek) stringResource(R.string.seek_to_line) else null,
        onLongClickLabel = stringResource(R.string.subtitle_actions), onLongClick = { show(true) },
    ) { if (canSeek) seek(timeMs) }.semantics { selected = current }.padding(start = 10.dp, top = 9.dp, bottom = 9.dp),
        verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f).graphicsLayer {
            transformOrigin = TransformOrigin(0f, .5f)
            val scale = .9f + .1f * light
            scaleX = scale
            scaleY = scale
            alpha = dim + (1f - dim) * light
        }, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            val overlap = if (row.optInt("overlap") == 1) stringResource(R.string.overlap_suffix) else ""
            if (named && speaker.isNotEmpty() || overlap.isNotEmpty()) Text(speaker + overlap,
                color = voices[(speaker.hashCode() and 0xffff) % voices.size], style = MaterialTheme.typography.labelMedium)
            Text(lead, color = Color.White, fontSize = if (long) 19.sp else 23.sp, lineHeight = if (long) 27.sp else 30.sp, fontWeight = FontWeight.Bold,
                style = LocalTextStyle.current.copy(lineBreak = LineBreak.Heading))
            if (second.isNotEmpty()) Text(second, color = Color.White.copy(.74f), fontSize = 15.sp, lineHeight = 21.sp)
        }
        Box(Modifier.width(54.dp).heightIn(min = 48.dp), contentAlignment = Alignment.Center) {
            val clipboard = LocalClipboard.current
            val scope = rememberCoroutineScope()
            androidx.compose.animation.AnimatedVisibility(current || browsing || menu, enter = fadeIn(), exit = fadeOut()) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    IconButton({ show(true) }, Modifier.testTag("subtitle.cueMenu")) {
                        Icon(Icons.Rounded.MoreHoriz, stringResource(R.string.cue_actions, "$time $speaker ${source.take(32)}"),
                            tint = Color.White.copy(.72f))
                    }
                    Text(time, Modifier.offset(y = (-8).dp), color = Color.White.copy(.6f), style = MaterialTheme.typography.labelSmall, maxLines = 1)
                }
            }
            PopMenu(menu, { show(false) }) {
                val entries = buildList {
                    add(R.string.edit_subtitle)
                    add(R.string.copy_source)
                    if (translated.isNotBlank()) add(R.string.copy_translation)
                    if (canSeek && store.playbackDuration > 0) add(R.string.regenerate_line)
                    if (store.supportsTranslation) add(R.string.retranslate_line)
                    if (row.optInt("canUndo") == 1) add(R.string.undo_translation)
                    if (translated.isNotBlank()) add(R.string.clear_line)
                }
                for (item in entries) {
                    val copy = item == R.string.copy_source || item == R.string.copy_translation
                    val label = stringResource(item)
                    PopMenuItem(
                        text = { Text(label) },
                        enabled = copy || store.canEditStudio,
                        onClick = {
                            show(false)
                            if (copy) {
                                val text = if (item == R.string.copy_source) source else translated
                                scope.launch {
                                    clipboard.setClipEntry(ClipEntry(ClipData.newPlainText(label, text)))
                                    if (android.os.Build.VERSION.SDK_INT < 33) store.note = store.message(R.string.copied)
                                }
                            } else action(item)
                        },
                    )
                }
            }
        }
    }
}
