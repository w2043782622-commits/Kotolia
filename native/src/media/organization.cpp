#include "bridge/command.hpp"
#include "links.hpp"
#include "series.hpp"

namespace kt {
namespace {
string folder_name(const string &text) {
    auto first = text.find_first_not_of(" \t\r\n");
    require(first != string::npos && text.size() <= 180 && text.find('\0') == string::npos,
            "Enter a valid folder name.", "invalid_folder_name");
    return text.substr(first, text.find_last_not_of(" \t\r\n") - first + 1);
}

bool sibling_exists(Database &db, const string &parent, const string &title, const string &except = "") {
    return !db.query("SELECT 1 FROM bookmark_folders WHERE coalesce(parent_id,'')=? AND title=? AND id<>?",
                     {parent, title, except}).empty();
}

void promote_contents(Database &db, const string &id, const string &parent) {
    if (!parent.empty())
        db.query("UPDATE bookmark_membership SET folder_id=? WHERE folder_id=?", {parent, id});
    // At the root, ON DELETE CASCADE unfiles the bookmarks. The deferred parent
    // reference allows a child to reuse its former parent's name during promotion.
    db.query("DELETE FROM bookmark_folders WHERE id=?", {id});
    for (const auto &child : db.query("SELECT id,title FROM bookmark_folders WHERE parent_id=?", {id})) {
        const auto original = str(child, "title");
        string name = original;
        for (int n = 2; sibling_exists(db, parent, name); ++n) {
            const string suffix = " (" + std::to_string(n) + ")";
            auto length = std::min(original.size(), 180 - suffix.size());
            while (length && length < original.size() && (original[length] & 0xc0) == 0x80)
                --length;
            name = original.substr(0, length) + suffix;
            if (sibling_exists(db, id, name))
                name = original;  // Preserve a pending sibling's existing name.
        }
        db.query("UPDATE bookmark_folders SET parent_id=nullif(?,''),title=? WHERE id=?",
                 {parent, name, child.at("id")});
    }
}

J bookmark_folder(Database &db, const J &q, const string &op, string id) {
    db.exec("BEGIN IMMEDIATE");
    string parent, title;
    if (!id.empty() || op != "bookmarkFolder") {
        auto current = db.query("SELECT parent_id,title FROM bookmark_folders WHERE id=?", {id});
        require(!current.empty(), "Folder not found", "folder_not_found");
        parent = str(current[0], "parent_id");
        title = str(current[0], "title");
    }
    if (op == "removeBookmarkFolder") {
        promote_contents(db, id, parent);
        db.exec("COMMIT");
        return J::object();
    }
    if (op == "bookmarkFolder")
        title = folder_name(str(q, "title"));
    if (op == "moveBookmarkFolder" || q.contains("parent")) {
        parent = q.at("parent").get<string>();
        if (!parent.empty()) {
            require(!db.query("SELECT 1 FROM bookmark_folders WHERE id=?", {parent}).empty(),
                    "Folder not found", "folder_not_found");
            require(db.query(R"(WITH RECURSIVE ancestors(id) AS (
                        SELECT ? UNION SELECT f.parent_id FROM bookmark_folders f
                        JOIN ancestors a ON f.id=a.id WHERE f.parent_id IS NOT NULL
                    ) SELECT 1 FROM ancestors WHERE id=?)", {parent, id}).empty(),
                    "A folder can’t be moved into itself or one of its subfolders.", "bookmark_folder_cycle");
        }
    }
    require(!sibling_exists(db, parent, title, id), "Folder name already in use", "folder_name_conflict");
    if (id.empty())
        id = db.uuid();
    db.query("INSERT INTO bookmark_folders(id,title,parent_id) VALUES(?,?,nullif(?,'')) "
             "ON CONFLICT(id) DO UPDATE SET title=excluded.title,parent_id=excluded.parent_id", {id, title, parent});
    db.exec("COMMIT");
    return {{"id", id}};
}
} // namespace

J Command::organize() {
    if (op == "bookmarkFolder" || op == "moveBookmarkFolder" || op == "removeBookmarkFolder")
        return bookmark_folder(db, q, op, id);
    if (op == "played") {
        sql("INSERT OR REPLACE INTO native_play_history(media_id,played) SELECT id,strftime('%s','now') "
            "FROM media_assets WHERE id=?", {id});
    } else if (op == "forgetPlayback") {
        sql("DELETE FROM native_play_history WHERE media_id=?", {id});
    } else if (op == "clearPlayback") {
        db.exec("DELETE FROM native_play_history");
    } else if (op == "historyPolicy") {
        int days = q.at("days");
        require(days == 0 || days == 7 || days == 30, "Invalid history policy");
        sql("INSERT OR REPLACE INTO native_history_policy VALUES(1,?)", {days});
    } else if (op == "captionPolicy") {
        const auto mode = str(q, "mode");
        require(mode == "inherit" || mode == "on" || mode == "off", "Invalid caption policy");
        sql("INSERT INTO native_viewing(media_id,captions) VALUES(?,?) ON CONFLICT(media_id) DO UPDATE SET "
            "captions=excluded.captions", {id, mode});
    } else if (op == "renameMedia" || op == "renameBookmark") {
        auto name = str(q, "name");
        auto first = name.find_first_not_of(" \t\r\n");
        require(first != string::npos && name.size() <= 4096 && name.find('\0') == string::npos,
                "Invalid display name");
        name = name.substr(first, name.find_last_not_of(" \t\r\n") - first + 1);
        sql(op == "renameMedia" ? "UPDATE media_assets SET title=? WHERE id=?"
                                : "UPDATE browser_bookmarks SET title=? WHERE id=?", {name, id});
    } else if (op == "saveMedia") {
        sql("UPDATE native_viewing SET hidden=0 WHERE media_id=?", {id});
    } else if (op == "folder") {
        title = folder_name(title);
        require(sql("SELECT 1 FROM native_folders WHERE title=? AND id<>?", {title, id}).empty(),
                "Folder name already in use");
        if (id.empty()) {
            id = db.uuid();
            sql("INSERT INTO native_folders(id,title) VALUES(?,?)", {id, title});
        } else {
            require(!sql("SELECT 1 FROM native_folders WHERE id=?", {id}).empty(), "Folder not found");
            sql("UPDATE native_folders SET title=? WHERE id=?", {title, id});
        }
        return {{"id", id}};
    } else if (op == "removeFolder") {
        sql("DELETE FROM native_folders WHERE id=?", {id});
    } else if (op == "removeBookmark") {
        sql("DELETE FROM browser_bookmarks WHERE id=?", {id});
    } else if (op == "moveBookmark" || op == "saveBookmark") {
        auto folder = str(q, "folder");
        db.exec("BEGIN IMMEDIATE");
        if (op == "saveBookmark") {
            require(web(url), "Only web links are supported");
            sql("INSERT INTO browser_bookmarks(id,url,title) VALUES(?,?,?) ON CONFLICT(url) DO NOTHING",
                {db.uuid(), url, title});
            id = sql("SELECT id FROM browser_bookmarks WHERE url=?", {url})[0]["id"];
        }
        if (folder.empty())
            sql("DELETE FROM bookmark_membership WHERE bookmark_id=?", {id});
        else {
            require(!sql("SELECT 1 FROM bookmark_folders WHERE id=?", {folder}).empty(),
                    "Folder not found", "folder_not_found");
            sql("INSERT INTO bookmark_membership(bookmark_id,folder_id) VALUES(?,?) ON CONFLICT(bookmark_id) "
                "DO UPDATE SET folder_id=excluded.folder_id", {id, folder});
        }
        db.exec("COMMIT");
    } else if (op == "moveMedia") {
        move_media(db, id, str(q, "folder"));
    } else if (op == "position") {
        db.exec("BEGIN IMMEDIATE");
        sql("INSERT INTO native_progress(media_id,position) VALUES(?,?) ON CONFLICT(media_id) DO UPDATE SET "
            "position=excluded.position",
            {id, q.at("position")});
        auto duration = q.at("duration");
        // Guard against corrupted values: keep the larger duration for progressive reads,
        // but replace a stored value that is absurdly larger than the fresh reading.
        sql("UPDATE media_assets SET updated_at=strftime('%s','now')," 
            "duration_ms=CASE WHEN duration_ms>?*10 THEN ? ELSE max(duration_ms,?) END WHERE "
            "id=?",
            {duration, duration, duration, id});
        db.exec("COMMIT");
    } else if (op == "favorite") {
        toggle_favorite(db, id);
    } else if (op == "visit" || op == "bookmark") {
        require(web(url), "Only web links are supported");
        if (op == "visit") {
            sql("DELETE FROM browser_history WHERE url=?", {url});
            sql("INSERT INTO browser_history(url,title) VALUES(?,?)", {url, title});
        } else if (sql("SELECT 1 FROM browser_bookmarks WHERE url=?", {url}).empty())
            sql("INSERT INTO browser_bookmarks(id,url,title) VALUES(?,?,?)", {db.uuid(), url, title});
        else
            sql("DELETE FROM browser_bookmarks WHERE url=?", {url});
    } else if (op == "clearHistory")
        db.exec("DELETE FROM browser_history");
    else if (op == "task") {
        require(media_source(url) && valid_path(id), "Invalid download URL");
        sql(R"(INSERT INTO download_tasks(id,url,title,stream_type,status,downloaded_bytes,total_bytes,etag,
             completed_segments,total_segments)
             VALUES(?,?,?,?,?,?,?,?,?,?) ON CONFLICT(id) DO UPDATE SET status=excluded.status,
             completed_segments=excluded.completed_segments,total_segments=excluded.total_segments,
             downloaded_bytes=excluded.downloaded_bytes,total_bytes=excluded.total_bytes,etag=excluded.etag)",
            {id, url, title, q.value("kind", "direct"), q.at("status"), q.value("bytes", 0LL),
             q.value("total", 0LL), str(q, "etag"), q.value("segments", 0), q.value("count", 0)});
        auto status = str(q, "status");
        rememberLink("task:" + id,
                     status == "completed" || status == "canceled" || rawUrl == url ? "" : rawUrl);
    }
    return J::object();
}
} // namespace kt
