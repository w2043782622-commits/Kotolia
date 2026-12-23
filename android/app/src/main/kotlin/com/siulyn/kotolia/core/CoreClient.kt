package com.siulyn.kotolia.core

import android.app.Application
import android.net.Uri
import com.siulyn.kotolia.AudioCore
import com.siulyn.kotolia.R
import com.siulyn.kotolia.diagnostics.Diagnostics
import java.security.MessageDigest
import kotlinx.coroutines.*
import org.json.JSONObject

/** A process-local fingerprint avoids decoding a large, unchanged timeline during status polling. */
internal fun changedDigest(previous: ByteArray?, bytes: ByteArray): ByteArray? {
    val digest = MessageDigest.getInstance("SHA-256").digest(bytes)
    return digest.takeUnless { it.contentEquals(previous) }
}

/** Owns the synchronous JNI boundary, UTF-8 payloads and borrowed file descriptors. */
internal class CoreClient(
    private val app: Application,
    private val referenceFor: (String) -> String,
    private val message: (Int) -> String,
    private val target: () -> String,
) {
    private val root = app.filesDir
    private val prefs = app.getSharedPreferences("options", 0)

    suspend fun request(op: String, vararg args: Pair<String, Any>): RowData =
        withContext(Dispatchers.IO) { decode(response(op, args)) }

    suspend fun <T> changedStudio(
        op: String, previous: ByteArray?, args: Array<out Pair<String, Any>>,
        build: (RowData, ByteArray) -> T,
    ): T? = withContext(Dispatchers.IO) {
        val bytes = response(op, args)
        val digest = changedDigest(previous, bytes) ?: return@withContext null
        build(decode(bytes), digest)
    }

    private fun response(op: String, args: Array<out Pair<String, Any>>): ByteArray {
        Diagnostics.start(app)
        val payload = obj(*args).put("op", op)
        if (op in listOf("studio", "import", "save") && !payload.has("target")) payload.put("target", target())
        if (op == "translate" || op == "listen" || op == "watch" || op == "translationIdle") {
            val minutes = prefs[Settings.translationIdleMinutes]
                .takeIf { it in TranslationBackend.idleOptions }?.toInt() ?: 10
            payload.put(if (op == "translationIdle") "minutes" else "idleMinutes", minutes)
            if (op != "translationIdle") {
                payload.put("prefixCacheMiB", prefs[Settings.prefixCacheMiB].toIntOrNull() ?: 64)
            }
        }
        if (payload.s("translationBackend") == "hexagon" && !TranslationBackend.prepareHexagon(app)) {
            payload.put("acceleratorUnavailable", true)
        }
        val reference = when (op) {
            "linkMedia" -> payload.s("reference")
            "asr", "watch", "checkReference", "embeddedTracks" ->
                referenceFor(payload.s("id"))
            else -> ""
        }
        val request = payload.toString().toByteArray()
        return if (reference.isEmpty()) AudioCore.call(root.path, request)
        else {
            val uri = Uri.parse(reference)
            checkForUser(uri.scheme == "content") { message(R.string.invalid_video_reference) }
            val file = app.contentResolver.openAssetFileDescriptor(uri, "r") ?: throw UserFailure(message(R.string.unable_to_open_the_original_video))
            file.use {
                val size = it.length
                checkForUser(size > 0) { message(R.string.unable_to_read_the_video_size) }
                AudioCore.call(root.path, request, it.parcelFileDescriptor.fd, it.startOffset, size)
            }
        }
    }

    private fun decode(response: ByteArray): RowData {
        val result = JSONObject(response.decodeToString())
        if (result.has("error")) {
            val raw = result.s("error")
            val code = result.optString("errorCode")
            val field = result.s("errorField").takeIf { code == "cloud_options" && it.isNotEmpty() }
            throw CoreFailure(code, coreErrorMessage(code, raw, message), field)
        }
        return result
    }
}
