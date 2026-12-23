#include "series.hpp"
#include "hash.hpp"
#include <algorithm>
#include <vector>
#include <regex>
#include <unordered_set>

namespace kt {
namespace {
struct Episode {
    string series, title;
    int number = 1;
};

// Only explicit episode markers qualify. Plain numbers may be dates, part
// of a movie title, resolutions or release tags. Keep seasons distinct.
Episode identify(const string &title) {
    if (title.size() > 1024 || title.find("://") != string::npos)
        return {};
    static const std::regex marker(
        R"(第[ \t]{0,4}([0-9]{1,4})[ \t]{0,4}(集|话|話)|[sS]([0-9]{1,2})[ ._-]?[eE]([0-9]{1,4})|[eE][pP](?:[iI][sS][oO][dD][eE])?[ ._-]{0,4}([0-9]{1,4}))");
    std::smatch match;
    if (!std::regex_search(title, match, marker))
        return {};
    const size_t start = match.position(), end = start + match.length();
    if (!match[1].matched) {
        auto word = [](char c) {
            return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9');
        };
        if ((start && word(title[start - 1])) || (end < title.size() && word(title[end])))
            return {};
    }
    const auto episode = std::stoi(match[1].matched ? match[1].str() :
                                   match[4].matched ? match[4].str() : match[5].str());
    string series = title.substr(0, start);
    const auto first = series.find_first_not_of(" \t\r\n");
    const auto last = series.find_last_not_of(" \t\r\n.-_([");
    if (!episode || first == string::npos || last == string::npos)
        return {};
    series = series.substr(first, last - first + 1);
    if (match[3].matched) {
        const int season = std::stoi(match[3].str());
        series += (season < 10 ? " S0" : " S") + std::to_string(season);
    }
    auto canonical = series;
    for (auto &c : canonical)
        if (c >= 'A' && c <= 'Z')
            c += 'a' - 'A';
    return {"series:" + hash_text(canonical), series, episode};
}

string checked_title(const string &raw) {
    auto start = raw.find_first_not_of(" \t\r\n"), end = raw.find_last_not_of(" \t\r\n");
    require(start != string::npos && end - start < 180 && raw.find('\0') == string::npos,
            "Enter a valid series name.", "invalid_series_name");
    return raw.substr(start, end - start + 1);
}

void check_folder(Database &db, const string &folder) {
    require(folder.empty() || !db.query("SELECT 1 FROM native_folders WHERE id=?", {folder}).empty(),
            "Folder not found", "folder_not_found");
}

void check_list(bool valid) {
    require(valid, "The episode list changed. Please try again.", "series_changed");
}

string series_for(Database &db, const string &media) {
    auto row = db.query("SELECT e.series_id FROM media_assets m LEFT JOIN native_episodes e ON "
                        "e.media_id=m.id WHERE m.id=?", {media});
    require(!row.empty(), "Video not found", "media_missing");
    return str(row[0], "series_id");
}

void toggle(Database &db, const string &series) {
    db.query("UPDATE native_series SET favorite=1-favorite WHERE id=?", {series});
}

void assign_folder(Database &db, const string &media, const string &folder) {
    if (folder.empty())
        db.query("DELETE FROM native_membership WHERE media_id=?", {media});
    else
        db.query("INSERT INTO native_membership(media_id,folder_id) VALUES(?,?) ON CONFLICT(media_id) "
                 "DO UPDATE SET folder_id=excluded.folder_id", {media, folder});
}

void assign_episodes(Database &db, const J &q, const string &series, bool reorder) {
    check_list(q.contains("mediaIds") && q.at("mediaIds").is_array());
    const auto &ids = q.at("mediaIds");
    check_list(!ids.empty() && ids.size() <= 9999);
    std::unordered_set<string> seen;
    for (const auto &item : ids) {
        check_list(item.is_string() && seen.insert(item.get<string>()).second);
        const auto existing = series_for(db, item);
        if (reorder)
            check_list(existing == series);
    }
    if (reorder)
        check_list(db.query("SELECT count(*) AS n FROM native_episodes WHERE series_id=?", {series})[0]["n"]
                   == ids.size());

    int first = 1;
    if (!reorder && q.contains("episode")) {
        const auto &number = q.at("episode");
        require(number.is_number_integer() && number >= 1 && number <= 9999,
                "Choose an episode number from 1 to 9999.", "invalid_episode");
        first = number.get<int>();
    } else if (!reorder) {
        first = db.query("SELECT coalesce(max(episode),0)+1 AS n FROM native_episodes WHERE series_id=?",
                         {series})[0]["n"];
    }
    const auto last = first + int(ids.size()) - 1;
    require(last <= 9999, "Choose an episode number from 1 to 9999.", "invalid_episode");

    // Temporarily free all affected slots in the same transaction. A failed
    // validation rolls back both the old memberships and any new series.
    for (const auto &media : ids)
        db.query("DELETE FROM native_episodes WHERE media_id=?", {media});
    require(db.query("SELECT 1 FROM native_episodes WHERE series_id=? AND episode BETWEEN ? AND ? LIMIT 1",
                     {series, first, last}).empty(), "That episode number is already in use.", "episode_conflict");
    for (const auto &media : ids)
        db.query("INSERT INTO native_episodes(media_id,series_id,episode) VALUES(?,?,?)", {media, series, first++});
    prune_series(db);
}
} // namespace

// Filename inference runs only once per new media identity. A later relink,
// download, detach or dissolve must never undo the user's explicit choice.
void infer_episode(Database &db, const string &media, const string &title) {
    auto entry = identify(title);
    if (entry.series.empty()) return;
    auto matched = db.query("SELECT id FROM native_series WHERE title=?", {entry.title});
    if (matched.empty()) {
        // A renamed automatic series keeps its original ID. A later import
        // using its old name must not be attached to that unrelated series.
        if (!db.query("SELECT 1 FROM native_series WHERE id=?", {entry.series}).empty())
            entry.series = "series:" + db.uuid();
        db.query("INSERT INTO native_series(id,title,automatic) VALUES(?,?,1)", {entry.series, entry.title});
    } else {
        entry.series = str(matched[0], "id");
    }
    // Ambiguous duplicates stay visible as standalone videos.
    db.query("INSERT INTO native_episodes(media_id,series_id,episode) VALUES(?,?,?) "
             "ON CONFLICT(series_id,episode) DO NOTHING", {media, entry.series, entry.number});
}

void initialize_series(Database &db) {
    // The library migration owns the transaction.
    if (db.query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='native_series'").empty()) {
        db.exec("CREATE TABLE native_series("
                "id TEXT PRIMARY KEY,title TEXT NOT NULL UNIQUE COLLATE NOCASE,"
                "folder_id TEXT REFERENCES native_folders(id) ON DELETE SET NULL,"
                "cover_id TEXT REFERENCES media_assets(id) ON DELETE SET NULL,"
                "favorite INTEGER NOT NULL DEFAULT 0,automatic INTEGER NOT NULL DEFAULT 0);"
                "CREATE TABLE native_episodes("
                "media_id TEXT PRIMARY KEY REFERENCES media_assets(id) ON DELETE CASCADE,"
                "series_id TEXT NOT NULL REFERENCES native_series(id) ON DELETE CASCADE,"
                "episode INTEGER NOT NULL CHECK(episode BETWEEN 1 AND 9999),UNIQUE(series_id,episode))");
        for (const auto &row : db.query("SELECT id,title FROM media_assets ORDER BY updated_at DESC,rowid DESC"))
            infer_episode(db, str(row, "id"), str(row, "title"));
        if (!db.query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='native_series_favorites'").empty())
            db.exec("UPDATE native_series SET favorite=1 WHERE id IN (SELECT series_id FROM native_series_favorites);"
                    "DROP TABLE native_series_favorites");
        db.exec("UPDATE native_series SET folder_id=(SELECT f.folder_id FROM native_episodes e "
                "JOIN native_membership f ON f.media_id=e.media_id WHERE e.series_id=native_series.id "
                "ORDER BY e.episode LIMIT 1)");
    }
}

void prune_series(Database &db) {
    db.exec("DELETE FROM native_series WHERE automatic=1 AND NOT EXISTS "
            "(SELECT 1 FROM native_episodes WHERE series_id=native_series.id);"
            "UPDATE native_series SET cover_id=NULL WHERE cover_id IS NOT NULL AND NOT EXISTS "
            "(SELECT 1 FROM native_episodes WHERE media_id=cover_id AND series_id=native_series.id)");
}

void toggle_favorite(Database &db, const string &id) {
    db.exec("BEGIN IMMEDIATE");
    db.query("UPDATE native_viewing SET hidden=0 WHERE media_id=?", {id});
    auto series = series_for(db, id);
    if (series.empty())
        db.query("INSERT INTO native_progress(media_id,favorite) VALUES(?,1) ON CONFLICT(media_id) DO UPDATE SET "
                 "favorite=1-favorite", {id});
    else
        toggle(db, series);
    db.exec("COMMIT");
}

void move_media(Database &db, const string &id, const string &folder) {
    db.exec("BEGIN IMMEDIATE");
    check_folder(db, folder);
    auto series = series_for(db, id);
    if (series.empty())
        assign_folder(db, id, folder);
    else
        db.query("UPDATE native_series SET folder_id=nullif(?,'') WHERE id=?", {folder, series});
    db.exec("COMMIT");
}

J manage_series(Database &db, const J &q) {
    const auto op = str(q, "op");
    auto id = str(q, "id");
    db.exec("BEGIN IMMEDIATE");
    const auto creating = op == "series" && id.empty();
    if (op == "seriesDetach") {
        const auto series = series_for(db, id);
        check_list(!series.empty());
        auto row = db.query("SELECT folder_id FROM native_series WHERE id=?", {series});
        assign_folder(db, id, str(row[0], "folder_id"));
        db.query("DELETE FROM native_episodes WHERE media_id=?", {id});
        prune_series(db);
    } else {
        auto current = db.query("SELECT title,folder_id FROM native_series WHERE id=?", {id});
        require(creating || !current.empty(), "Series not found", "series_missing");
        if (op == "series") {
            if (creating) id = "series:" + db.uuid();
            string title = creating || q.contains("title") ? checked_title(str(q, "title")) : str(current[0], "title");
            require(db.query("SELECT 1 FROM native_series WHERE title=? AND id<>?", {title, id}).empty(),
                    "Series name already in use", "series_name_conflict");
            const auto folder = !creating && !q.contains("folder") ? str(current[0], "folder_id") : str(q, "folder");
            check_folder(db, folder);
            db.query("INSERT INTO native_series(id,title,folder_id) VALUES(?,?,nullif(?,'')) ON CONFLICT(id) "
                     "DO UPDATE SET title=excluded.title,folder_id=excluded.folder_id,automatic=0", {id, title, folder});
            if (q.contains("mediaIds") && q.at("mediaIds") != J::array())
                assign_episodes(db, q, id, false);
            if (q.contains("coverId")) {
                const auto cover = str(q, "coverId");
                require(cover.empty() || !db.query("SELECT 1 FROM native_episodes WHERE series_id=? AND media_id=?",
                                                   {id, cover}).empty(),
                        "Choose an episode from this series as the cover.", "invalid_series_cover");
                db.query("UPDATE native_series SET cover_id=nullif(?,'') WHERE id=?", {cover, id});
            }
        } else if (op == "seriesFavorite") {
            toggle(db, id);
        } else if (op == "seriesDissolve") {
            for (const auto &row : db.query("SELECT media_id FROM native_episodes WHERE series_id=?", {id}))
                assign_folder(db, str(row, "media_id"), str(current[0], "folder_id"));
            db.query("DELETE FROM native_series WHERE id=?", {id});
        } else {
            assign_episodes(db, q, id, op == "seriesOrder");
        }
    }
    db.exec("COMMIT");
    return {{"id", id}};
}
} // namespace kt
