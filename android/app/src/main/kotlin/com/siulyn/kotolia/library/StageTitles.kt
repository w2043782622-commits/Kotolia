package com.siulyn.kotolia.library

import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.shared.clock

/** A title that only exists on its server so far. The library adds it once it is played. */
internal val RowData.remoteTitle: RowData? get() = if (s("id").startsWith(remotePrefix)) optJSONObject("remote") else null
private const val remotePrefix = "remote:"

private val videoFile = Regex("""^(.+)\.(mp4|mkv|mov|m4v|webm)$""", RegexOption.IGNORE_CASE)

/** A share only knows file names. The extension reads better as a detail than as part of the title. */
internal val RowData.fileTitle: Pair<String, String>?
    get() = if (optBoolean("Folder")) null else videoFile.matchEntire(s("Title"))?.let { it.groupValues[1] to it.groupValues[2].uppercase() }

/** Year and length. Servers that only send a ready-made line keep it. */
internal val RowData.titleDetail: String
    get() = listOfNotNull(optInt("Year").takeIf { it > 0 }?.toString(), optLong("Duration").takeIf { it > 0 }?.let(::clock))
        .joinToString("  ·  ").ifEmpty { s("Detail") }

/** Stands in for a server title wherever a library film is expected. */
internal fun standIn(server: MediaServer, item: RowData): RowData =
    RowData().put("id", remotePrefix + item.s("ID") + item.s("Source")).put("title", item.fileTitle?.first ?: item.s("Title"))
        .put("kind", "online_stream").put("url", item.s("Source").ifEmpty { "nas://${server.id}/" })
        .put("poster", item.s("Poster")).put("remote", item)

/** What one server can put on the stage. Films already started keep their progress, and posters come from the server. */
internal fun stageTitles(server: MediaServer, items: List<RowData>, framed: List<RowData>, media: List<RowData>): List<RowData> {
    val known = media.filter { it.serverId == server.id }
    val sources = items.filter { it.s("Source").isNotEmpty() }.associateBy { it.s("Source") }
    val urls = known.map { it.s("url") }.toSet()
    return known.map { video ->
        val poster = sources[video.s("url")]?.widePicture.orEmpty()
        if (poster.isEmpty()) video else RowData(video.toString()).put("poster", poster)
    } + (items.filter { it.widePicture.isNotEmpty() } + framed).filter { it.s("Source") !in urls }.map { standIn(server, it).put("poster", it.widePicture) }
}
