package com.siulyn.kotolia.browser

import android.webkit.WebView
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import com.siulyn.kotolia.playback.LevelFeedback
import com.siulyn.kotolia.playback.ZoomFeedback
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.suspendCancellableCoroutine
import org.json.JSONObject
import kotlin.coroutines.resume

/** Leave hit testing and drawing to the page. Only observe native requests and pinch feedback. */
@Composable
internal fun WebPlayerControls(media: WebMedia, web: WebView, id: Int) {
    var pinching by remember { mutableStateOf(false) }
    var percent by remember { mutableIntStateOf(100) }
    LaunchedEffect(web, id) {
        while (isActive) {
            val next = if (web.isShown && web.hasWindowFocus()) suspendCancellableCoroutine<JSONObject?> { task ->
                web.evaluateJavascript("document[Symbol.for('kotolia.inline')]?.nativeStatus($id)") { raw ->
                    if (task.isActive) task.resume(runCatching { JSONObject(raw) }.getOrNull())
                }
            } else null
            media.adjustable = next?.optInt("levels") == 1
            val hint = next?.optInt("zoomHint") ?: 0
            pinching = hint in 50..250
            if (pinching) percent = hint
            if (next?.optBoolean("scan") == true && media.info.optInt("layerID") == id) media.scan(web)
            delay(if (pinching) 24 else if (next == null) 180 else 85)
        }
    }
    if (media.info.optInt("expanded") == 1) {
        Box(Modifier.fillMaxSize().displayCutoutPadding()) {
            ZoomFeedback(percent, pinching, Modifier.align(Alignment.TopCenter))
            media.adjustment?.let { (light, level) -> LevelFeedback(light, level, Modifier.align(Alignment.TopCenter)) }
        }
    }
}
