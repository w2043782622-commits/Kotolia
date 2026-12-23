package com.siulyn.kotolia.subtitles

import androidx.compose.animation.core.*
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s

/** The whole film was listened to and nobody spoke in it. */
internal val RowData.heardNothing: Boolean
    get() = list("rows").isEmpty() && list("runs").find { it.s("id") == s("run") }
        ?.let { it.optInt("watch") == 1 && it.s("status") == "done" } == true

/** One line, two layers: pale for what was heard, coral for what can be read, like a film that buffers and plays. */
@Composable
internal fun CaptionMeter(amount: Float, behind: Float = 0f) {
    val heard by animateFloatAsState(behind.coerceIn(0f, 1f), tween(700, easing = FastOutSlowInEasing), label = "heard")
    val drawn by animateFloatAsState(amount.coerceIn(0f, 1f), tween(700, easing = FastOutSlowInEasing), label = "caption meter")
    Canvas(Modifier.fillMaxWidth().padding(end = 8.dp).height(3.dp)) {
        val middle = size.height / 2
        fun line(color: Color, end: Float) = drawLine(color, Offset(middle, middle), Offset(end, middle), size.height, StrokeCap.Round)
        line(Color.White.copy(.16f), size.width - middle)
        if (heard > 0f) line(Color.White.copy(.42f), middle + (size.width - size.height) * heard)
        if (drawn > 0f) line(Color(0xFFFF9A85), middle + (size.width - size.height) * drawn)
    }
}

/** Work that stopped part of the way: how far it came, and one touch to go on from there. */
@Composable
internal fun RestCard(title: String, detail: String, amount: Float, action: String, tag: String, enabled: Boolean, resume: () -> Unit) {
    val room = MaterialTheme.colorScheme
    val paper = lerp(room.primary, Color.White, .68f)
    Row(Modifier.fillMaxWidth().padding(top = 10.dp).background(Color.White.copy(.08f), RoundedCornerShape(20.dp))
        .padding(start = 14.dp, top = 8.dp, end = 10.dp, bottom = 8.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Box(Modifier.size(34.dp), contentAlignment = Alignment.Center) {
            val drawn = remember { Animatable(0f) }
            LaunchedEffect(amount) { drawn.animateTo(amount.coerceIn(0f, 1f), tween(700, easing = FastOutSlowInEasing)) }
            Canvas(Modifier.matchParentSize().padding(2.dp)) {
                val line = Stroke(3.dp.toPx(), cap = StrokeCap.Round)
                drawCircle(Color.White.copy(.16f), style = line)
                if (drawn.value > 0f) drawArc(room.primary, -90f, 360f * drawn.value, false, Offset.Zero, Size(size.width, size.height), style = line)
            }
            Icon(Icons.Rounded.Pause, null, Modifier.size(15.dp), tint = paper)
        }
        Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}) {
            Text(title, color = Color.White, style = MaterialTheme.typography.titleSmall)
            if (detail.isNotEmpty()) Text(detail, color = Color.White.copy(.7f), style = MaterialTheme.typography.bodySmall)
        }
        Button(resume, Modifier.heightIn(min = 40.dp).testTag(tag), enabled, shape = CircleShape,
            colors = ButtonDefaults.buttonColors(paper, lerp(room.background, Color.Black, .3f)), contentPadding = PaddingValues(horizontal = 16.dp)) {
            Text(action, style = MaterialTheme.typography.labelLarge, fontWeight = FontWeight.SemiBold)
        }
    }
}
