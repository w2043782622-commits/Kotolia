#include "database/database.hpp"
#include "data.hpp"
#include <iostream>

using namespace kt;

namespace {
int version(Database &db) {
    return db.query("PRAGMA user_version")[0]["user_version"];
}

void rejected(Database &db, int original, const string &code) {
    try {
        db.init();
    } catch (const Failure &error) {
        require(error.code == code && version(db) == original, "Unexpected migration failure");
        return;
    }
    throw std::runtime_error("Unsafe migration accepted");
}

void upgrade() {
    Database db(":memory:");
    db.exec(schema);
    db.exec("PRAGMA user_version=1;"
            "INSERT INTO media_assets(id,title,local_path,source_type) VALUES('a','Film','a.mp4','imported');"
            "INSERT INTO transcription_runs(id,media_id,asr_model_id,status) VALUES('r','a','model','done');"
            "INSERT INTO transcript_utterances(run_id,seq_index,start_ms,end_ms,raw_text) VALUES('r',1,0,100,'kept');"
            "INSERT INTO browser_bookmarks(id,url,title) VALUES('b','https://example.org','Bookmark');"
            "CREATE TABLE bookmark_folders(id TEXT PRIMARY KEY,title TEXT);"
            "CREATE TABLE bookmark_membership(bookmark_id TEXT PRIMARY KEY,folder_id TEXT);"
            "INSERT INTO bookmark_folders VALUES('f','Folder');"
            "INSERT INTO bookmark_membership VALUES('b','f');"
            "CREATE INDEX bookmark_parent ON bookmark_folders(title)");
    // A name collision after both renames must undo the earlier v2 step too.
    rejected(db, 1, "database_failure");
    require(db.query("SELECT 1 FROM sqlite_master WHERE name='native_series'").empty() &&
            db.query("SELECT folder_id FROM bookmark_membership")[0]["folder_id"] == "f",
            "Partial upgrade survived rollback");
    db.exec("DROP INDEX bookmark_parent");
    db.init();
    require(version(db) == 4 && db.query("SELECT raw_text FROM transcript_utterances")[0]["raw_text"] == "kept" &&
            db.query("SELECT local_path FROM media_assets")[0]["local_path"] == "a.mp4" &&
            db.query("SELECT folder_id FROM bookmark_membership WHERE bookmark_id='b'")[0]["folder_id"] == "f",
            "Legacy rows changed");
    db.exec("INSERT INTO native_progress(media_id,position,favorite,selected) VALUES('a',42000,1,'r');"
            "PRAGMA user_version=1");
    db.init();
    db.init();
    require(db.query("SELECT 1 FROM native_progress WHERE position=42000 AND favorite=1 AND selected='r'").size() == 1,
            "Native preferences changed");
    db.exec("PRAGMA user_version=99");
    rejected(db, 99, "database_too_new");
    require(db.query("SELECT 1 FROM media_assets").size() == 1, "Newer data changed");
}

void single_step() {
    Database db(":memory:");
    db.init();
    require(version(db) == 4, "Fresh database not initialized");
    db.exec("DROP TABLE bookmark_membership; DROP TABLE bookmark_folders; PRAGMA user_version=2;"
            "PRAGMA foreign_keys=OFF; INSERT INTO native_progress(media_id) VALUES('missing')");
    rejected(db, 2, "database_integrity_failed");
    require(db.query("SELECT 1 FROM native_progress").size() == 1, "Orphan silently removed");
    db.exec("INSERT INTO media_assets(id,title,local_path,source_type) VALUES('missing','Film','a.mp4','imported')");
    db.init();
    require(version(db) == 4 && db.query("PRAGMA foreign_key_check").empty(), "Retry failed");
}

void download_times() {
    Database db(":memory:");
    db.init();
    db.exec("DROP TABLE native_downloads; PRAGMA user_version=3;"
            "INSERT INTO media_assets(id,title,local_path,source_type,source_url,created_at) VALUES"
            "('a','Watched first','a.mp4','downloaded','https://example.org/a',100),"
            "('b','No task','b.mp4','downloaded','https://example.org/b',200),"
            "('c','Imported','c.mp4','imported',NULL,300);"
            "INSERT INTO download_tasks(id,title,url,stream_type,status,created_at) VALUES"
            "('t','Watched first','https://example.org/a','direct','completed',500),"
            "('u','Watched first','https://example.org/a','direct','canceled',900)");
    db.init();
    const auto rows = db.query("SELECT media_id,finished FROM native_downloads ORDER BY media_id");
    require(rows.size() == 2 && rows[0]["finished"] == 500 && rows[1]["finished"] == 200,
            "Download times not recovered");
}
} // namespace

int main() {
    try {
        upgrade();
        single_step();
        download_times();
        Database unknown(":memory:");
        unknown.exec("CREATE TABLE unrelated(id INTEGER)");
        rejected(unknown, 0, "database_unrecognized");
        std::cout << "Database migrations passed\n";
        return 0;
    } catch (const std::exception &e) {
        std::cerr << e.what() << '\n';
        return 1;
    }
}
