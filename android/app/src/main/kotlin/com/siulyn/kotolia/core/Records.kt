package com.siulyn.kotolia.core

import org.json.JSONObject

internal typealias RowData = JSONObject

internal fun RowData.s(key: String) = if (isNull(key)) "" else optString(key)

internal fun RowData.list(key: String): List<RowData> {
    val a = optJSONArray(key) ?: return emptyList()
    return List(a.length()) { a.getJSONObject(it) }
}

internal fun obj(vararg args: Pair<String, Any>) =
    JSONObject().also { data -> args.forEach { data.put(it.first, it.second) } }

/** The state response is replaced as one unit after a reload. */
internal class LibrarySnapshot(private val data: RowData = RowData()) {
    val media by lazy { data.list("media") }
    val streams by lazy { data.list("streams") }
    val models by lazy { data.list("models").map(::ModelRecord) }
    val modelPacks by lazy { data.list("modelPacks") }
    val folders by lazy { data.list("folders") }
    val series by lazy { data.list("series").map(::SeriesRecord) }
    val bookmarkFolders by lazy { data.list("bookmarkFolders") }
    val bookmarks by lazy { data.list("bookmarks").map(::BookmarkRecord) }
    val history by lazy { data.list("history").map(::BookmarkRecord) }
    val downloads by lazy { data.list("tasks").map(::DownloadRecord) }
    val historyDays get() = data.optInt("historyDays")
    val faithfulPrompt get() = data.s("faithfulPrompt")
    val defaults get() = data.optJSONObject("defaults")
}

@JvmInline
internal value class BookmarkRecord(val row: RowData) {
    val id get() = row.s("id")
    val url get() = row.s("url")
    val title get() = row.s("title")
}

@JvmInline
internal value class SeriesRecord(val row: RowData) {
    val id get() = row.s("id")
    val folder get() = row.s("folder")
    val favorite get() = row.optInt("favorite") == 1
}

@JvmInline
internal value class DownloadRecord(private val row: RowData) {
    val id get() = row.s("id")
    val title get() = row.s("title")
    val url get() = row.s("url")
    val createdAt get() = row.optLong("created_at")
    val bytes get() = row.optLong("downloaded_bytes")
    val total get() = row.optLong("total_bytes")
    val segments get() = row.optInt("completed_segments")
    val count get() = row.optInt("total_segments")
    val failed get() = row.s("status") == "failed"
}

@JvmInline
internal value class ModelRecord(private val row: RowData) {
    val id get() = row.s("id")
    val category get() = row.s("category")
    val name get() = row.s("name")
    val ready get() = row.optBoolean("ready")
    val unavailable get() = row.optBoolean("unavailable")
    val transferBytes get() = row.optLong("size")
    val artifacts get() = row.list("artifacts").map(::ModelArtifact)
    val installBytes get() = artifacts.sumOf { it.installBytes }
    val notices get() = row.list("notices")
}

@JvmInline
internal value class ModelArtifact(private val row: RowData) {
    val id get() = row.s("artifactId")
    val transferBytes get() = row.getLong("transferSizeBytes")
    val installBytes get() = row.optLong("installedSizeBytes")
    val mirrors get() = row.list("mirrors").map { it.s("url") }
}
