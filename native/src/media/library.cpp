#include "bridge/command.hpp"
#include "hash.hpp"
#include "models/catalog.hpp"
#include "models/install.hpp"
#include "links.hpp"
#include "bridge/work.hpp"
#include "job.hpp"
#include "series.hpp"
#include <unistd.h>

namespace kt {
J Command::state() {
    const int days = sql("SELECT coalesce((SELECT days FROM native_history_policy),0) AS days")[0]["days"];
    if (days) sql("DELETE FROM native_play_history WHERE played < strftime('%s','now') - ? * 86400", {days});
    db.exec("BEGIN");
    auto media =
        sql(R"(SELECT m.id,m.title,m.local_path AS path,m.source_url AS url,m.source_type AS kind,
        coalesce(v.hidden,0) AS hidden,coalesce(v.captions,'inherit') AS captionPolicy,
        m.rowid AS addedOrder,coalesce(d.finished,0) AS downloadedAt,coalesce(h.seq,0) AS playedOrder,
        r.handle AS reference,m.file_size_bytes AS size,m.sampled_fingerprint AS fingerprint,
        m.duration_ms AS duration,coalesce(p.position,0) AS position,coalesce(s.favorite,p.favorite,0) AS favorite,
        coalesce(s.id,m.id) AS seriesId,coalesce(s.title,m.title) AS seriesTitle,
        coalesce(e.episode,1) AS episode,coalesce(s.cover_id,'') AS coverId,
        coalesce(CASE WHEN s.id IS NULL THEN f.folder_id ELSE s.folder_id END,'') AS folder,
        (SELECT count(*) FROM transcription_runs WHERE media_id=m.id) AS tracks
        FROM media_assets m LEFT JOIN native_progress p ON p.media_id=m.id
        LEFT JOIN native_viewing v ON v.media_id=m.id LEFT JOIN native_play_history h ON h.media_id=m.id
        LEFT JOIN native_episodes e ON e.media_id=m.id LEFT JOIN native_series s ON s.id=e.series_id
        LEFT JOIN native_membership f ON f.media_id=m.id LEFT JOIN native_references r ON r.media_id=m.id
        LEFT JOIN native_downloads d ON d.media_id=m.id
        ORDER BY favorite DESC,m.updated_at DESC,m.rowid DESC)");
    auto series = sql("SELECT id,title,coalesce(cover_id,'') AS coverId,coalesce(folder_id,'') AS folder,"
                      "favorite FROM native_series ORDER BY favorite DESC,title COLLATE NOCASE");
    auto folders = sql("SELECT id,title FROM native_folders ORDER BY title COLLATE NOCASE");
    db.exec("COMMIT");
    auto models = catalog()["models"];
    for (auto &m : models) {
        m["ready"] = ready(root, m);
        int64_t size = 0;
        for (auto &a : m["artifacts"]) {
            size += a.at("transferSizeBytes").get<int64_t>();
            // Reorder this response only. The pinned artifact and fallback URLs stay the same.
            auto &mirrors = a.at("mirrors");
            if (q.value("preferCN", false)) {
                std::stable_partition(mirrors.begin(), mirrors.end(),
                                      [](const J &source) { return str(source, "region") == "CN"; });
            }
        }
        m["size"] = size;
#ifndef KT_LLAMA
        if (m["category"] == "translation")
            m["unavailable"] = true;
#endif
    }
    auto tasks = sql(
        "SELECT * FROM download_tasks WHERE status NOT IN ('completed','canceled') ORDER BY rowid DESC");
    restoreLinks(media, "media:");
    restoreLinks(tasks, "task:");
    J streams = J::array(), library = J::array();
    for (auto &item : media) {
        if (item["hidden"] == 1) streams.push_back(std::move(item));
        else library.push_back(std::move(item));
    }
    return {{"media", library}, {"streams", streams}, {"historyDays", days},
            {"series", series},
            {"folders", folders},
            {"models", models},
            {"modelPacks", model_packs(models)},
            {"defaults", catalog()["defaults"]},
            {"faithfulPrompt", prompts().at("faithful")},
            {"bookmarkFolders", sql(R"(
                WITH RECURSIVE tree(id,title,parent,path) AS (
                    SELECT id,title,'',title FROM bookmark_folders WHERE parent_id IS NULL
                    UNION ALL
                    SELECT f.id,f.title,t.id,t.path || ' / ' || f.title
                    FROM bookmark_folders f JOIN tree t ON f.parent_id=t.id
                ) SELECT * FROM tree ORDER BY path COLLATE NOCASE,id)")},
            {"bookmarks", sql("SELECT b.*,coalesce(m.folder_id,'') AS folder FROM browser_bookmarks b "
                              "LEFT JOIN bookmark_membership m ON m.bookmark_id=b.id ORDER BY b.rowid DESC")},
            {"history", sql("SELECT url,title,visited_at AS visited FROM browser_history ORDER BY id DESC LIMIT 100")},
            {"tasks", tasks}};
}

namespace {
void finish_download(Database &db, const string &media) {
    db.query("INSERT INTO native_downloads(media_id,finished) SELECT id,CAST(strftime('%s','now') AS INTEGER) "
             "FROM media_assets WHERE id=? AND source_type='downloaded' "
             "ON CONFLICT(media_id) DO UPDATE SET finished=excluded.finished", {media});
}
} // namespace

J Command::media_command() {
    if (op == "linkMedia") {
        auto handle = str(q, "reference");
        require(!handle.empty() && handle.size() <= 512 * 1024 && !title.empty(), "Invalid video reference");
        const auto fingerprint = source.fingerprint();
        auto ext = title.substr(title.find_last_of('.') + 1);
        if (ext.empty() || ext.size() > 8 || ext.find_first_not_of(
                "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ") != string::npos)
            ext = "mp4";
        db.exec("BEGIN IMMEDIATE");
        const auto matches = sql("SELECT m.id,r.handle FROM media_assets m JOIN native_references r "
                                 "ON r.media_id=m.id WHERE m.sampled_fingerprint=?", {fingerprint});
        string prior;
        if (matches.empty()) {
            id = db.uuid();
            sql("INSERT INTO media_assets(id,title,local_path,source_type,file_size_bytes,sampled_fingerprint)"
                " VALUES(?,?,?,'imported',?,?)",
                {id,title,"linked/" + id + "." + ext,source.length,fingerprint});
            infer_episode(db, id, title);
        } else {
            id = str(matches[0], "id");
            prior = str(matches[0], "handle");
            sql("UPDATE media_assets SET title=?,local_path=? WHERE id=?", {title,"linked/" + id + "." + ext,id});
        }
        sql("INSERT INTO native_references(media_id,handle) VALUES(?,?) ON CONFLICT(media_id) DO UPDATE "
            "SET handle=excluded.handle", {id,handle});
        db.exec("COMMIT");
        return {{"id",id},{"previous",prior}};
    }
    if (op == "add") {
        bool online = media_source(url) && path.empty();
        require(online || valid_path(path), "Invalid media path");
        auto previous =
            online ? sql("SELECT id FROM media_assets WHERE source_type IN ('online_stream','downloaded') "
                         "AND source_url=? ORDER BY source_type LIMIT 1",
                         {url})
                   : sql("SELECT id FROM media_assets WHERE local_path=?", {path});
        const bool temporary = online && q.value("playOnly", false);
        const auto page = stableUrl(str(q, "page"));
        const auto video = str(q, "videoKey");
        const auto pageKey = temporary && web(page) && !video.empty() && video.size() <= 128
                                 ? hash_text(page + "\n" + video) : string{};
        if (previous.empty() && !pageKey.empty()) {
            previous = sql("SELECT m.id FROM native_viewing v JOIN media_assets m ON v.media_id=m.id "
                           "WHERE page_key=? AND m.source_type IN ('online_stream','downloaded')", {pageKey});
            if (!previous.empty())
                sql("UPDATE media_assets SET source_url=? WHERE id=? AND source_type='online_stream'",
                    {url, previous[0]["id"]});
        }
        string digest;
        if (!online && previous.empty() && path.rfind("media/", 0) == 0 &&
            !access((root + "/" + path).c_str(), R_OK)) {
            if (q.value("preview", false)) {
                Job download;
                digest = hash_file(root + "/" + path, download);
            } else {
                Work work;
                auto &job = work.job();
                digest = hash_file(root + "/" + path, job);
            }
            auto same = sql("SELECT id,local_path FROM media_assets WHERE full_sha256=?", {digest});
            if (!same.empty()) {
                auto original = str(same[0], "local_path");
                if (valid_path(original) && !access((root + "/" + original).c_str(), R_OK))
                    unlink((root + "/" + path).c_str());
                else
                    sql("UPDATE media_assets SET local_path=? WHERE id=?", {path, same[0]["id"]});
                finish_download(db, str(same[0], "id"));
                return {{"id", same[0]["id"]}};
            }
            // Keep the existing timeline, playback position and favorite on offline conversion.
            if (media_source(url)) {
                // A browser refresh may already have rotated the source URL while
                // this transfer is finishing. Prefer its original online row.
                const auto owner = q.value("preview", false) ? str(q, "streamId") : string{};
                auto stream = sql(
                    "SELECT id FROM media_assets WHERE (id=? OR source_url=?) AND source_type='online_stream' "
                    "ORDER BY (id=?) DESC LIMIT 1", {owner, url, owner});
                if (!stream.empty()) {
                    id = stream[0]["id"];
                    db.exec("BEGIN IMMEDIATE");
                    sql("UPDATE media_assets SET local_path=?,full_sha256=?,source_type='downloaded' WHERE "
                        "id=?",
                        {path, digest, id});
                    sql("UPDATE native_viewing SET hidden=0 WHERE media_id=?", {id});
                    finish_download(db, id);
                    db.exec("COMMIT");
                    rememberLink("media:" + id, "");
                    return {{"id", id}};
                }
            }
        }
        if (previous.empty()) {
            db.exec("BEGIN IMMEDIATE");
            id = db.uuid();
            sql("INSERT INTO media_assets(id,title,local_path,source_type,source_url,full_sha256) "
                "VALUES(?,?,?,?,?,?)",
                {id, title, online ? "online/" + id : path,
                 online     ? "online_stream"
                 : media_source(url) ? "downloaded"
                            : "imported",
                 url, digest.empty() ? J(nullptr) : J(digest)});
            if (temporary)
                sql("INSERT INTO native_viewing(media_id,hidden) VALUES(?,1)", {id});
            else infer_episode(db, id, title);
            finish_download(db, id);
            db.exec("COMMIT");
        } else
            id = previous[0]["id"];
        if (!pageKey.empty())
            sql("UPDATE OR IGNORE native_viewing SET page_key=? WHERE media_id=? AND page_key IS NULL", {pageKey,id});
        if (online && !temporary)
            sql("UPDATE native_viewing SET hidden=0 WHERE media_id=?", {id});
        if (online)
            rememberLink("media:" + id, url == rawUrl ? "" : rawUrl);
        return {{"id", id}};
    }
    if (op == "delete") {
        Work work;
        db.exec("BEGIN IMMEDIATE");
        auto previous = sql("SELECT local_path,source_type FROM media_assets WHERE id=?", {id});
        sql("DELETE FROM media_assets WHERE id=?", {id});
        prune_series(db);
        db.exec("COMMIT");
        rememberLink("media:" + id, "");
        if (!previous.empty() && !id.empty() && id.find_first_not_of("0123456789abcdefABCDEF-") == string::npos) {
            for (auto suffix : {".jpg", ".time"})
                unlink((root + "/covers/" + id + suffix).c_str());
        }
        if (!previous.empty() && previous[0]["source_type"] != "online_stream") {
            path = previous[0]["local_path"];
            if (valid_path(path) && path.rfind("media/", 0) == 0 &&
                sql("SELECT 1 FROM media_assets WHERE local_path=?", {path}).empty())
                unlink((root + "/" + path).c_str());
        }
    }
    return J::object();
}
} // namespace kt
