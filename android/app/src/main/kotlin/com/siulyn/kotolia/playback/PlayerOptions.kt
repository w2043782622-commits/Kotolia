package com.siulyn.kotolia.playback

import android.content.SharedPreferences
import androidx.compose.runtime.*
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.unit.IntSize
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.core.content.edit
import com.siulyn.kotolia.app.LibraryStore

internal enum class ScreenDirection(val id: String) {
    Video("video"), System("system"), Landscape("landscape"), Portrait("portrait");

    companion object {
        const val KEY = "fullscreenDirection"

        fun fromId(id: String?) = entries.firstOrNull { it.id == id }

        fun saved(prefs: SharedPreferences) =
            fromId(prefs.getString(KEY, null)) ?: if (prefs.getBoolean("autoRotateFullscreen", true)) Video else System

        fun rotated(isLandscape: Boolean) = if (isLandscape) Portrait else Landscape
    }
}
internal enum class VideoFit { Fit, Fill, Stretch, Widescreen, Standard }

/** Playback-only overrides are scoped to this media. Hold speed, caption size and placement are preferences. */
@Stable
internal class PlayerOptions(private val prefs: SharedPreferences, hold: Float, initialFullscreen: Boolean = false) {
    var texture = java.lang.ref.WeakReference<android.view.TextureView>(null)
    var defaultFullscreen by mutableStateOf(initialFullscreen)
    var fullscreenChoice by mutableStateOf<Boolean?>(null)
    var fullscreen: Boolean
        get() = fullscreenChoice ?: defaultFullscreen
        set(value) { fullscreenChoice = value }
    var rotationLocked by mutableStateOf(false)
    var drawer by mutableStateOf(false)
    var adjusting by mutableStateOf(false)
    var fit by mutableStateOf(VideoFit.Fit)
    var zoom by mutableFloatStateOf(1f)
    var pan by mutableStateOf(Offset.Zero)
    private var zoomBeforePinch: Float? = null

    fun transform(viewport: IntSize, aspect: Float, focus: Offset, movement: Offset, scale: Float) {
        if (!fullscreen || !scale.isFinite() || scale <= 0f) return
        val old = zoom
        if (scale != 1f && zoomBeforePinch == null) zoomBeforePinch = old
        zoom = (old * scale).coerceIn(minOf(old, 1f), 3f)
        pan = pictureOffset(pan, focus, movement, zoom / old, zoom, viewport, aspect)
    }

    fun adjustZoom(value: Float) {
        zoomBeforePinch = null
        zoom = value
        pan = Offset.Zero
    }

    var speed by mutableFloatStateOf(1f)
    var adjustment by mutableStateOf<Pair<Boolean, Float>?>(null)
    var muted by mutableStateOf(false)
    var direction by mutableStateOf(ScreenDirection.saved(prefs))
    var priorOrientation: Int? = null
    var rotationAvailable by mutableStateOf(false)
    val swipeToSeek = prefs.getBoolean("swipeToSeek", true)
    var mode by mutableStateOf(prefs.getString("subtitleMode", "bilingual") ?: "bilingual")
        private set
    var lastMode by mutableStateOf(mode)
        private set
    var font by mutableIntStateOf(prefs.getString("font", null)?.toIntOrNull()?.coerceIn(12, 32) ?: 16)
        private set
    var holdSpeed by mutableFloatStateOf(hold)
        private set
    var box by mutableStateOf(SubtitleBox().let {
        SubtitleBox(
            prefs.getFloat("captionX", it.x), prefs.getFloat("captionY", it.y),
            prefs.getFloat("captionWidth", it.width), prefs.getFloat("captionHeight", it.height),
        ).constrained(0f, 0f)
    })

    fun display(value: String) {
        if (mode != "hidden") lastMode = mode
        mode = value
    }

    fun toggleCaptions() = display(if (mode == "hidden") lastMode else "hidden")

    fun chooseHoldSpeed(value: Float) {
        holdSpeed = value
        prefs.edit { putString("holdSpeed", value.toString()) }
    }

    fun chooseFont(value: Int) {
        font = value
        prefs.edit { putString("font", value.toString()) }
    }

    fun adjustBox() {
        drawer = false
        fullscreen = true
        if (mode == "hidden") toggleCaptions()
        adjusting = true
    }

    fun saveBox() {
        prefs.edit {
            putFloat("captionX", box.x)
            putFloat("captionY", box.y)
            putFloat("captionWidth", box.width)
            putFloat("captionHeight", box.height)
        }
    }

    fun lockBox() {
        saveBox()
        adjusting = false
    }

    fun exitFullscreen() {
        adjustZoom(zoomBeforePinch ?: zoom)
        priorOrientation = null
        direction = ScreenDirection.saved(prefs)
        rotationLocked = false
        fullscreen = false
    }
}

@Composable
internal fun rememberPlayerOptions(store: LibraryStore): PlayerOptions =
    rememberSaveable(saver = listSaver(
        save = { options: PlayerOptions ->
            with(options) { listOf(fullscreen, rotationLocked, fit.name, zoom, speed, muted, mode, lastMode, direction.name,
                fullscreenChoice != null) }
        },
        restore = { saved ->
            PlayerOptions(store.prefs, store.holdSpeed, saved[0] as Boolean).apply {
                if (saved.getOrNull(9) != false) fullscreenChoice = saved[0] as Boolean
                rotationLocked = saved[1] as Boolean
                fit = VideoFit.valueOf(saved[2] as String)
                zoom = saved[3] as Float
                speed = saved[4] as Float
                muted = saved[5] as Boolean
                display(saved[7] as String)
                display(saved[6] as String)
                saved.getOrNull(8)?.let { direction = ScreenDirection.valueOf(it as String) }
            }
        },
    )) { PlayerOptions(store.prefs, store.holdSpeed, store.selected?.optInt("tracks") == 0) }
