package com.siulyn.kotolia.subtitles

import androidx.compose.runtime.*
import com.siulyn.kotolia.core.CaptionWindow
import java.net.HttpURLConnection
import java.util.UUID
import java.util.concurrent.atomic.AtomicReference

internal enum class CaptionOperation(val generatesTimeline: Boolean) {
    Recognize(true), OriginalOnly(true), Bilingual(true), Regenerate(false), Translate(false);

    val allowsAutoTranslation get() = this == Recognize

    companion object {
        fun playback(regenerating: Boolean, bilingual: Boolean, local: Boolean, automatic: Boolean) = when {
            regenerating -> Regenerate
            bilingual -> Bilingual
            // A manual online request for original subtitles must stay original-only.
            !local && !automatic -> OriginalOnly
            else -> Recognize
        }
    }
}

/** Mutable state for the current subtitle job. Recognition and translation progress can overlap. */
internal class CaptionTask {
    private enum class Input { Idle, Preparing, Listening, Inference }
    private var input by mutableStateOf(Input.Idle)
    var media by mutableStateOf("")
        private set
    var generating by mutableStateOf(false)
        private set
    var following = false
        private set
    val listening get() = input == Input.Listening
    val inferring get() = input == Input.Inference
    val progress = CaptionProgress()
    var attempt: WindowAttempt? = null
    private val sequential = AtomicReference<HttpURLConnection?>(null)
    val connection get() = attempt?.connection ?: sequential

    fun begin(id: String, follow: Boolean, generate: Boolean) {
        media = id
        following = follow
        generating = generate
        input = Input.Preparing
        progress.reset()
    }

    fun listen() { input = Input.Listening }
    fun infer() { input = Input.Inference }

    fun finish() {
        media = ""
        input = Input.Idle
        attempt = null
        sequential.set(null)
        following = false
        generating = false
        progress.reset()
    }
}

/** One attempt per reader, including retries of the same time range. */
internal class WindowAttempt(
    val window: CaptionWindow, private var ready: (() -> Unit)? = null,
) {
    val token = UUID.randomUUID().toString()
    val connection = AtomicReference<HttpURLConnection?>(null)
    var interrupted = false
        private set

    fun interrupt(position: Long): Boolean {
        if (interrupted || window.contains(position)) return false
        interrupted = true
        ready = null
        return true
    }

    fun confirm(end: Long) {
        if (end != window.end || interrupted) return
        val publish = ready
        ready = null
        publish?.invoke()
    }
}
