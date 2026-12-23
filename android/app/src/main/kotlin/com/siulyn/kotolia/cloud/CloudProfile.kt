package com.siulyn.kotolia.cloud

import com.siulyn.kotolia.R
import com.siulyn.kotolia.core.CoreFailure
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.obj
import com.siulyn.kotolia.core.s
import java.net.URI
import org.json.JSONObject

internal const val FLASH_URL = "https://api.deepseek.com/chat/completions"
internal const val FLASH_MODEL = "deepseek-flash"
internal const val FLASH_NAME = "DeepSeek Flash"

internal enum class CloudIssue(val label: Int, val retry: Boolean = false) {
    Configuration(R.string.core_cloud_profile), Parameters(R.string.core_cloud_options),
    Prompt(R.string.cloud_prompt_error), Credential(R.string.cloud_key_error),
    Authentication(R.string.cloud_auth_error), Model(R.string.cloud_model_error),
    Unsupported(R.string.cloud_unsupported), Redirect(R.string.cloud_redirect), Security(R.string.cloud_security_error),
    Connection(R.string.cloud_connection_error, true), Timeout(R.string.cloud_timeout, true),
    Throttled(R.string.cloud_rate_limit, true), Unavailable(R.string.cloud_unavailable, true),
    InvalidReply(R.string.core_cloud_reply), Storage(R.string.cloud_storage_error),
    Interrupted(R.string.cloud_interrupted),
}

/** Only these fixed failure codes can cross from transport to the UI. */
internal class CloudFailure(
    val issue: CloudIssue, val retryAfterMs: Long = 0L, val reserved: String? = null,
) : Exception(issue.name)

internal fun CloudHost.cloudMessage(error: CloudFailure): String =
    error.reserved?.let { localizedContext.getString(R.string.cloud_reserved_field, it) } ?: message(error.issue.label)

internal fun endpoint(raw: String): String {
    val uri = try { URI(raw.trim()) } catch (_: Exception) { throw CloudFailure(CloudIssue.Configuration) }
    val path = uri.rawPath.orEmpty().trimEnd('/')
    if (uri.scheme != "https" || uri.host.isNullOrBlank() || uri.rawUserInfo != null || uri.rawQuery != null ||
        uri.rawFragment != null || uri.port !in -1..65535 || uri.port == 0 || uri.rawAuthority.endsWith(':') ||
        uri.normalize().rawPath != uri.rawPath || '%' in path || "//" in path ||
        path.contains("/v1/v1", true) || path.contains("/chat/completions/", true))
        throw CloudFailure(CloudIssue.Configuration)
    val suffix = when {
        path.isEmpty() -> "/v1/chat/completions"
        path.endsWith("/chat/completions") -> path
        else -> "$path/chat/completions"
    }
    return "https://${uri.rawAuthority}$suffix"
}

internal data class CloudProfile(
    val name: String = FLASH_NAME,
    val address: String = FLASH_URL,
    val model: String = FLASH_MODEL,
    val deepSeek: Boolean = true,
    val concurrency: Int = 4,
    val context: Int = 10,
    val retries: Int = 2,
    val thinking: Boolean = false,
    val prompt: String = "",
    val extra: String = "",
    val revision: String = "",
) {
    fun normalized(): CloudProfile {
        if (deepSeek && (address != FLASH_URL || model != FLASH_MODEL)) throw CloudFailure(CloudIssue.Configuration)
        if (name.length > 80 || model.isBlank() || model.toByteArray().size > 256 ||
            model.any { it.isISOControl() } || address.length > 2048)
            throw CloudFailure(CloudIssue.Configuration)
        if (prompt.toByteArray().size > 1024) throw CloudFailure(CloudIssue.Prompt)
        if (extra.toByteArray().size > 8192 || concurrency !in 1..8 || retries !in 0..4 || context !in 0..20)
            throw CloudFailure(CloudIssue.Parameters)
        val destination = endpoint(address)
        return copy(
            name = name.trim().ifBlank { URI(destination).host.take(80) },
            address = destination, model = model.trim(), prompt = prompt.trim(),
        )
    }

    fun encode() = obj(
        "name" to name, "address" to address, "model" to model, "deepSeek" to deepSeek,
        "concurrency" to concurrency, "context" to context, "retries" to retries, "thinking" to thinking,
        "prompt" to prompt, "extra" to extra, "revision" to revision,
    ).toString()

    override fun toString() = "CloudProfile"

    companion object {
        fun decode(encoded: String?): CloudProfile? = try {
            val value = JSONObject(encoded ?: "")
            CloudProfile(
                name = value.s("name"), address = value.s("address"), model = value.s("model"),
                deepSeek = value.getBoolean("deepSeek"), concurrency = value.getInt("concurrency"),
                context = value.getInt("context"), retries = value.getInt("retries"),
                thinking = value.getBoolean("thinking"), prompt = value.s("prompt"), extra = value.s("extra"),
                revision = value.getString("revision"),
            ).normalized().takeIf { it.revision.matches(Regex("[0-9a-fA-F]{64}")) }
        } catch (_: Exception) { null }
    }
}

/** Bound platform JSON parser recursion before parsing provider replies. */
internal fun withinJsonDepth(text: String, limit: Int): Boolean {
    var depth = 0
    var quoted = false
    var escaped = false
    for (c in text) {
        if (quoted) {
            if (escaped) escaped = false
            else if (c == '\\') escaped = true
            else if (c == '"') quoted = false
        } else when (c) {
            '"' -> quoted = true
            '{', '[' -> if (++depth > limit) return false
            '}', ']' -> if (--depth < 0) return false
        }
    }
    return depth == 0 && !quoted
}

internal suspend fun CloudHost.validateCloudProfile(draft: CloudProfile): CloudProfile {
    val profile = draft.normalized()
    val result: RowData = try {
        request(
            "cloudProfile", "model" to profile.model, "endpoint" to profile.address, "thinking" to profile.thinking,
            "deepseek" to profile.deepSeek, "extraText" to profile.extra,
        )
    } catch (error: CoreFailure) {
        throw CloudFailure(if (error.code == "cloud_options") CloudIssue.Parameters else CloudIssue.Configuration,
            reserved = error.field)
    }
    return profile.copy(revision = result.s("revision"), extra = result.getJSONObject("extra").toString())
}
