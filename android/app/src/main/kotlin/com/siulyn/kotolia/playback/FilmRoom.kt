package com.siulyn.kotolia.playback

import com.siulyn.kotolia.core.MediaRecord
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.unit.dp
import androidx.core.graphics.scale
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.library.rememberAmbient
import com.siulyn.kotolia.library.rememberCover
import com.siulyn.kotolia.shared.KotoliaTheme
import com.siulyn.kotolia.shared.StatusBarOnPicture

/** The lights are down while a film plays, in either appearance, and the walls take the film's colour. */
@Composable
internal fun FilmRoom(store: LibraryStore, media: MediaRecord, content: @Composable () -> Unit) {
    val ambient = rememberAmbient(store, media.row)
    val shade by animateColorAsState(lerp(ambient.shade, Color.Black, .18f), tween(500), label = "Room")
    val accent by animateColorAsState(lerp(ambient.glow, Color.White, .58f), tween(500), label = "Accent")
    fun raised(amount: Float) = lerp(shade, lerp(accent, Color.White, .4f), amount)
    StatusBarOnPicture(true)
    KotoliaTheme(dark = true) {
        MaterialTheme(MaterialTheme.colorScheme.copy(
            background = shade, onBackground = Color.White, onSurface = Color.White, onSurfaceVariant = Color.White.copy(.72f),
            primary = accent, onPrimary = shade, primaryContainer = raised(.24f), onPrimaryContainer = Color.White,
            secondaryContainer = raised(.2f), onSecondaryContainer = Color.White,
            surface = raised(.09f), surfaceVariant = raised(.18f), surfaceContainerLow = raised(.07f), surfaceContainer = raised(.11f),
            surfaceContainerHigh = raised(.14f), surfaceContainerHighest = raised(.2f), outlineVariant = Color.White.copy(.2f))) {
            CompositionLocalProvider(LocalContentColor provides Color.White, content = content)
        }
    }
}

/** Light spilling from the screen onto the wall behind it. */
@Composable
internal fun FilmGlow(store: LibraryStore, media: MediaRecord, fullscreen: Boolean) {
    val cover = rememberCover(store, media.row)
    // A few pixels are all a blur this wide needs, and they stay soft where blurring is unavailable.
    val light = remember(cover) { cover?.scale(24, 14)?.asImageBitmap() }
    val room = MaterialTheme.colorScheme.background
    val dark by animateFloatAsState(if (fullscreen) 1f else 0f, tween(320), label = "Lights")
    val lit by animateFloatAsState(if (light != null) .62f else 0f, tween(700), label = "Glow")
    Box(Modifier.fillMaxSize().background(room).clipToBounds()) {
        if (light != null) Image(light, null, Modifier.align(Alignment.TopCenter).fillMaxWidth().fillMaxHeight(.56f)
            .graphicsLayer { scaleX = 1.25f; scaleY = 1.15f; alpha = lit }.blur(48.dp),
            contentScale = ContentScale.Crop, filterQuality = FilterQuality.High)
        Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0f to room.copy(.30f), .32f to room.copy(.42f), .58f to room)))
        Box(Modifier.fillMaxSize().graphicsLayer { alpha = dark }.background(Color.Black))
    }
}
