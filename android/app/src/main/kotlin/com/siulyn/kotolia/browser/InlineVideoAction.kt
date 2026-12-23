package com.siulyn.kotolia.browser

import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.s

/** Only accept actions from this document for the video currently displayed. */
internal sealed interface InlineVideoAction {
    data object Generate : InlineVideoAction
    data object Stop : InlineVideoAction
    data object Download : InlineVideoAction
    data class Save(
        val videoKey: String, val duration: Long, val position: Long,
        val cover: String, val coverTime: Long,
    ) : InlineVideoAction

    companion object {
        fun decode(result: RowData, ticket: String, source: String): InlineVideoAction? {
            val intent = result.optJSONObject("inlineIntent") ?: return null
            if (intent.s("ticket") != ticket || intent.s("source") != source) return null
            val live = result.optInt("liveStream") != 0
            return when (intent.s("name")) {
                "generate" -> Generate
                "stop" -> Stop
                "download" -> if (live) null else Download
                "save" -> {
                    val duration = result.optLong("duration")
                    if (live || duration <= 0) return null
                    Save(result.s("videoKey"), duration, result.optLong("time"),
                        intent.s("cover"), intent.optLong("time"))
                }
                else -> null
            }
        }
    }
}
