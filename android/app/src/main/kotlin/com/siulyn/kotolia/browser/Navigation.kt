package com.siulyn.kotolia.browser

import com.siulyn.kotolia.core.Messenger
import com.siulyn.kotolia.core.CoreCommand
import com.siulyn.kotolia.R
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.library.webCover

internal val videoPattern =
    Regex("\\.(mp4|m4v|mov|webm|m3u8|flv|mkv)(?:[?#]|$)", RegexOption.IGNORE_CASE)

internal fun LibraryStore.watch(link: String, name: String, start: Long = 0L, page: String = "", videoKey: String = "", tracks: org.json.JSONArray? = null) {
    launch {
        val url = address(link)
        val id = request(CoreCommand.addPlayable(url, name, page, videoKey)).s("id")
        if (start > 0) request(CoreCommand.History.position(id, start, 0))
        reload()
        val item = playableMedia.first { it.s("id") == id }
        select(if (tracks == null) item else org.json.JSONObject(item.toString()).put("webTracks", tracks))
    }
}

internal suspend fun LibraryStore.saveInlineVideo(
    source: String, title: String, page: String, save: InlineVideoAction.Save,
): String {
    val id = request(CoreCommand.addPlayable(source, title, page, save.videoKey)).s("id")
    request(CoreCommand.saveMedia(id))
    webCover(id, save.cover, save.coverTime)
    if (save.position > 0) request(CoreCommand.History.position(id, save.position, save.duration))
    reload()
    return id
}

internal fun Messenger.address(text: String) =
    com.siulyn.kotolia.core.address(text) { message(R.string.enter_a_valid_url) }
