package com.siulyn.kotolia.cloud

import com.siulyn.kotolia.core.CoreFailure
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s
import org.json.JSONObject

/** No media, time, cue identifier or speaker information is included in the provider payload. */
internal suspend fun CloudHost.translateCloudText(
    profile: CloudProfile, credential: Credential,
    source: String, previous: String, target: String, style: String, instructions: String,
): String {
    val body = try {
        request(
            "cloudRequest", "model" to profile.model, "style" to style, "target" to target,
            "translationPrompt" to instructions, "thinking" to profile.thinking, "deepseek" to profile.deepSeek,
            "extra" to JSONObject(profile.extra.ifBlank { "{}" }), "text" to source, "previous" to previous,
        ).getJSONObject("body")
    } catch (error: CoreFailure) {
        throw CloudFailure(if (error.code == "invalid_prompt") CloudIssue.Prompt else CloudIssue.Parameters)
    }
    val result = cloud.transport.complete(profile.address, credential, body)
    return try {
        request("cloudReply", "body" to result).s("text").ifBlank { throw CloudFailure(CloudIssue.InvalidReply) }
    } catch (_: CoreFailure) { throw CloudFailure(CloudIssue.InvalidReply) }
}

internal suspend fun CloudHost.testCloudConnection(profile: CloudProfile, entered: String, id: String?) {
    val key = cloud.credential(profile.address, entered, id)
    translateCloudText(profile, key, "See you tomorrow.", "", "zh-CN", "natural", "")
}

internal suspend fun CloudHost.listCloudModels(address: String, entered: String, id: String?): List<String> {
    val destination = endpoint(address)
    val key = cloud.credential(destination, entered, id)
    val reply = cloud.transport.models(destination, key)
    return reply.list("data").mapNotNull { it.opt("id") as? String }
        .filter { it.isNotBlank() && it.toByteArray().size <= 256 && it.none(Char::isISOControl) }
        .distinct().sorted().take(256).ifEmpty { throw CloudFailure(CloudIssue.InvalidReply) }
}
