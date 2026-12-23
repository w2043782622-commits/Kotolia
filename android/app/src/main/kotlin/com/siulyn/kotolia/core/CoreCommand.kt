package com.siulyn.kotolia.core

import org.json.JSONArray

/**
 * One library action for the shared core. Screens choose an action here and never spell its wire name.
 * Streaming, inference and cloud workers keep their own protocols beside their transport.
 */
internal class CoreCommand private constructor(val op: String, vararg val args: Pair<String, Any>) {
    companion object {
        val migrate = CoreCommand("migrate")
        fun state(preferCN: Boolean) = CoreCommand("state", "preferCN" to preferCN)

        fun addFile(title: String, path: String) = CoreCommand("add", "title" to title, "path" to path)
        fun addLink(url: String, title: String) = CoreCommand("add", "url" to url, "title" to title)

        /** A page video or stream stays out of the library until it is saved. */
        fun addPlayable(url: String, title: String) =
            CoreCommand("add", "url" to url, "title" to title, "playOnly" to true)
        fun addPlayable(url: String, title: String, page: String, videoKey: String) =
            CoreCommand("add", "url" to url, "title" to title, "playOnly" to true, "page" to page, "videoKey" to videoKey)
        fun addDownload(url: String, title: String, path: String, streamId: String) = CoreCommand(
            "add", "url" to url, "title" to title, "path" to path, "preview" to true, "streamId" to streamId,
        )
        fun linkOriginal(title: String, reference: String) =
            CoreCommand("linkMedia", "title" to title, "reference" to reference)
        fun checkOriginal(id: String) = CoreCommand("checkReference", "id" to id)

        fun saveMedia(id: String) = CoreCommand("saveMedia", "id" to id)
        fun deleteMedia(id: String) = CoreCommand("delete", "id" to id)
        fun renameMedia(id: String, name: String) = CoreCommand("renameMedia", "id" to id, "name" to name)
        fun moveMedia(id: String, folder: String) = CoreCommand("moveMedia", "id" to id, "folder" to folder)
        fun toggleFavorite(id: String) = CoreCommand("favorite", "id" to id)
        fun cancelDownload(id: String, url: String) =
            CoreCommand("task", "id" to id, "url" to url, "status" to "canceled")

        /** An empty identifier creates a folder. */
        fun saveFolder(id: String, title: String) = CoreCommand("folder", "id" to id, "title" to title)
        fun removeFolder(id: String) = CoreCommand("removeFolder", "id" to id)
    }

    object History {
        fun played(id: String) = CoreCommand("played", "id" to id)
        fun position(id: String, position: Long, duration: Long) =
            CoreCommand("position", "id" to id, "position" to position, "duration" to duration)
        fun forgetPlayback(id: String) = CoreCommand("forgetPlayback", "id" to id)
        val clearPlayback = CoreCommand("clearPlayback")
        fun keepPlayback(days: Int) = CoreCommand("historyPolicy", "days" to days)
        fun visit(url: String, title: String) = CoreCommand("visit", "url" to url, "title" to title)
        val clearVisits = CoreCommand("clearHistory")
    }

    object Bookmarks {
        /** Adds the page, or removes it when it is already saved. */
        fun toggle(url: String, title: String) = CoreCommand("bookmark", "url" to url, "title" to title)
        fun save(url: String, title: String, folder: String) =
            CoreCommand("saveBookmark", "url" to url, "title" to title, "folder" to folder)
        fun rename(id: String, name: String) = CoreCommand("renameBookmark", "id" to id, "name" to name)
        fun move(id: String, folder: String) = CoreCommand("moveBookmark", "id" to id, "folder" to folder)
        fun remove(id: String) = CoreCommand("removeBookmark", "id" to id)

        fun createFolder(title: String, parent: String) =
            CoreCommand("bookmarkFolder", "title" to title, "parent" to parent)
        fun renameFolder(id: String, title: String) = CoreCommand("bookmarkFolder", "id" to id, "title" to title)
        fun moveFolder(id: String, parent: String) = CoreCommand("moveBookmarkFolder", "id" to id, "parent" to parent)
        fun removeFolder(id: String) = CoreCommand("removeBookmarkFolder", "id" to id)
    }

    object Series {
        fun create(title: String, folder: String) = CoreCommand("series", "title" to title, "folder" to folder)
        fun create(title: String, folder: String, first: String, episode: Int) = CoreCommand(
            "series", "title" to title, "folder" to folder, "mediaIds" to JSONArray(listOf(first)), "episode" to episode,
        )
        fun rename(id: String, title: String) = CoreCommand("series", "id" to id, "title" to title)
        fun move(id: String, folder: String) = CoreCommand("series", "id" to id, "folder" to folder)
        fun cover(id: String, episode: String) = CoreCommand("series", "id" to id, "coverId" to episode)
        fun add(id: String, media: List<String>, episode: Int) =
            CoreCommand("seriesAdd", "id" to id, "mediaIds" to JSONArray(media), "episode" to episode)
        fun order(id: String, media: List<String>) =
            CoreCommand("seriesOrder", "id" to id, "mediaIds" to JSONArray(media))
        fun toggleFavorite(id: String) = CoreCommand("seriesFavorite", "id" to id)
        fun detach(media: String) = CoreCommand("seriesDetach", "id" to media)
        fun dissolve(id: String) = CoreCommand("seriesDissolve", "id" to id)
    }

    object Subtitles {
        fun studio(id: String, target: String) = CoreCommand("studio", "id" to id, "target" to target)
        fun export(id: String, format: String, mode: String, target: String, run: String, translation: String) =
            CoreCommand("export", "id" to id, "format" to format, "mode" to mode, "target" to target,
                "run" to run, "translation" to translation)
        fun embeddedTracks(id: String, target: String) = CoreCommand("embeddedTracks", "id" to id, "target" to target)
        fun useEmbedded(id: String, index: Int, selection: Array<Pair<String, Any>>) =
            CoreCommand("embeddedTracks", "id" to id, "index" to index, *selection)
        fun useText(id: String, segments: JSONArray, language: String, selection: Array<Pair<String, Any>>) =
            CoreCommand("reuseText", "id" to id, "language" to language, *selection, "segments" to segments)

        /** Subtitles copied from a page have no language or earlier selection. */
        fun usePageText(id: String, text: String) = CoreCommand(
            "reuseText", "id" to id, "manualTrack" to true, "segments" to JSONArray().put(obj("content" to text)),
        )
        fun playlistTracks(master: String, target: String) =
            CoreCommand("captionPlan", "content" to master, "target" to target)
        fun playlistParts(playlist: String) = CoreCommand("captionPlan", "content" to playlist)
        fun rankTracks(tracks: List<RowData>, target: String) =
            CoreCommand("captionPlan", "target" to target, "tracks" to JSONArray(tracks))
    }

    object Models {
        fun install(id: String) = CoreCommand("install", "id" to id)
        fun remove(id: String) = CoreCommand("removeModel", "id" to id)
        val releaseTranslation = CoreCommand("releaseTranslation")

        /** The core client adds the saved number of minutes. */
        val translationIdle = CoreCommand("translationIdle")
        val voiceprintUsage = CoreCommand("voiceprintUsage")
        val clearVoiceprints = CoreCommand("clearVoiceprints")
    }
}
