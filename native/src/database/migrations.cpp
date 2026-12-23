#include "migrations.hpp"
#include "database.hpp"
#include "data.hpp"
#include "media/series.hpp"

namespace kt {
namespace {
void create_library(Database &db) {
    require(db.query("SELECT 1 FROM sqlite_master WHERE name NOT GLOB 'sqlite_*' LIMIT 1").empty(),
            "Unable to open library", "database_unrecognized");
    db.exec(schema);
}

void native_library(Database &db) {
    // Earlier native releases added some or all of these tables without bumping v1.
    db.exec("CREATE TABLE IF NOT EXISTS native_viewing("
            "media_id TEXT PRIMARY KEY REFERENCES media_assets(id) ON DELETE CASCADE,"
            "hidden INTEGER NOT NULL DEFAULT 0, captions TEXT NOT NULL DEFAULT 'inherit', page_key TEXT UNIQUE);"
            "CREATE TABLE IF NOT EXISTS native_play_history("
            "seq INTEGER PRIMARY KEY AUTOINCREMENT,media_id TEXT UNIQUE REFERENCES media_assets(id) ON DELETE CASCADE,"
            "played INTEGER NOT NULL);"
            "CREATE TABLE IF NOT EXISTS native_history_policy(singleton INTEGER PRIMARY KEY CHECK(singleton=1),days INTEGER NOT NULL)");
    db.exec("CREATE TABLE IF NOT EXISTS native_progress(media_id TEXT PRIMARY KEY REFERENCES "
            "media_assets(id) ON DELETE CASCADE, position INTEGER NOT NULL DEFAULT 0, favorite INTEGER NOT "
            "NULL DEFAULT 0, selected TEXT, translated TEXT)");
    db.exec("CREATE TABLE IF NOT EXISTS native_cue_languages("
            "utterance_id INTEGER PRIMARY KEY REFERENCES transcript_utterances(id) ON DELETE CASCADE,"
            "lang TEXT NOT NULL)");
    db.exec("CREATE TABLE IF NOT EXISTS native_translation_pauses("
            "run_id TEXT PRIMARY KEY REFERENCES transcription_runs(id) ON DELETE CASCADE,"
            "original_only INTEGER NOT NULL)");
    db.exec("CREATE TABLE IF NOT EXISTS native_translation_undo("
            "version TEXT NOT NULL REFERENCES translation_runs(id) ON DELETE CASCADE,"
            "cue INTEGER NOT NULL REFERENCES transcript_utterances(id) ON DELETE CASCADE,"
            "previous TEXT,edited INTEGER NOT NULL,PRIMARY KEY(version,cue))");
    db.exec("CREATE TABLE IF NOT EXISTS native_selection_generations("
            "media_id TEXT PRIMARY KEY REFERENCES media_assets(id) ON DELETE CASCADE,"
            "generation INTEGER NOT NULL DEFAULT 0)");
    // A source speaker is already a private identity within its run. These
    // empty relations can link confirmed identities across episodes without
    // copying the vectors or adding memberships on import or recognition.
    db.exec("CREATE TABLE IF NOT EXISTS native_voice_libraries("
            "id INTEGER PRIMARY KEY,label TEXT NOT NULL);"
            "CREATE TABLE IF NOT EXISTS native_voice_identities("
            "id INTEGER PRIMARY KEY,library_id INTEGER NOT NULL REFERENCES native_voice_libraries(id) "
            "ON DELETE CASCADE,display_name TEXT,UNIQUE(library_id,id));"
            "CREATE TABLE IF NOT EXISTS native_voice_members("
            "library_id INTEGER NOT NULL,identity_id INTEGER NOT NULL,"
            "speaker_id TEXT NOT NULL REFERENCES speakers(id) ON DELETE CASCADE,"
            "FOREIGN KEY(library_id,identity_id) REFERENCES native_voice_identities(library_id,id) "
            "ON DELETE CASCADE,PRIMARY KEY(library_id,speaker_id));"
            "CREATE INDEX IF NOT EXISTS native_voice_member_speaker ON native_voice_members(speaker_id)");
    // Only a generation token and immutable subtitle IDs cross the network wait.
    // Saving a new cut or switching versions invalidates late responses.
    db.exec("CREATE TABLE IF NOT EXISTS native_cloud_sessions("
            "media_id TEXT PRIMARY KEY REFERENCES media_assets(id) ON DELETE CASCADE,"
            "run_id TEXT NOT NULL REFERENCES transcription_runs(id) ON DELETE CASCADE,"
            "version TEXT NOT NULL REFERENCES translation_runs(id) ON DELETE CASCADE,"
            "session TEXT UNIQUE NOT NULL,cue INTEGER NOT NULL,max_cue INTEGER NOT NULL)");
    db.exec("CREATE TRIGGER IF NOT EXISTS native_cloud_change AFTER UPDATE OF selected,translated "
            "ON native_progress WHEN OLD.selected IS NOT NEW.selected OR OLD.translated IS NOT NEW.translated "
            "BEGIN DELETE FROM native_cloud_sessions WHERE media_id=NEW.media_id AND NOT "
            "(cue>0 AND max_cue=0 AND run_id=NEW.selected AND version=NEW.translated); END");
    db.exec("CREATE TABLE IF NOT EXISTS native_folders("
            "id TEXT PRIMARY KEY,title TEXT NOT NULL UNIQUE COLLATE NOCASE)");
    db.exec("CREATE TABLE IF NOT EXISTS native_membership("
            "media_id TEXT PRIMARY KEY REFERENCES media_assets(id) ON DELETE CASCADE,"
            "folder_id TEXT NOT NULL REFERENCES native_folders(id) ON DELETE CASCADE)");
    initialize_series(db);
    db.exec("CREATE TABLE IF NOT EXISTS native_references("
            "media_id TEXT PRIMARY KEY REFERENCES media_assets(id) ON DELETE CASCADE, handle TEXT NOT NULL)");
}

void bookmark_tree(Database &db) {
    if (!db.query("SELECT 1 FROM pragma_table_info('bookmark_folders') WHERE name='parent_id'").empty())
        return;
    // Copy both tables before dropping either to preserve folder assignments.
    const bool legacy = !db.query("SELECT 1 FROM sqlite_master WHERE type='table' "
                                  "AND name='bookmark_folders'").empty();
    if (legacy) {
        db.exec("ALTER TABLE bookmark_folders RENAME TO legacy_bookmark_folders;"
                "ALTER TABLE bookmark_membership RENAME TO legacy_bookmark_membership");
    }
    db.exec("CREATE TABLE bookmark_folders("
            "id TEXT PRIMARY KEY,title TEXT NOT NULL COLLATE NOCASE,"
            "parent_id TEXT REFERENCES bookmark_folders(id) DEFERRABLE INITIALLY DEFERRED);"
            "CREATE UNIQUE INDEX bookmark_sibling_name ON bookmark_folders(coalesce(parent_id,''),title);"
            "CREATE INDEX bookmark_parent ON bookmark_folders(parent_id);"
            "CREATE TABLE bookmark_membership("
            "bookmark_id TEXT PRIMARY KEY REFERENCES browser_bookmarks(id) ON DELETE CASCADE,"
            "folder_id TEXT NOT NULL REFERENCES bookmark_folders(id) ON DELETE CASCADE)");
    if (legacy) {
        db.exec("INSERT INTO bookmark_folders(id,title) SELECT id,title FROM legacy_bookmark_folders;"
                "INSERT INTO bookmark_membership SELECT bookmark_id,folder_id FROM legacy_bookmark_membership;"
                "DROP TABLE legacy_bookmark_membership; DROP TABLE legacy_bookmark_folders");
    }
}

void download_times(Database &db) {
    db.exec("CREATE TABLE IF NOT EXISTS native_downloads("
            "media_id TEXT PRIMARY KEY REFERENCES media_assets(id) ON DELETE CASCADE,finished INTEGER NOT NULL);"
            // Older downloads kept no finish time. The start of their task is closer than the
            // creation of the row, which may date from an earlier online viewing.
            "INSERT OR IGNORE INTO native_downloads(media_id,finished) "
            "SELECT m.id,CAST(coalesce((SELECT max(t.created_at) FROM download_tasks t "
            "WHERE t.url=m.source_url AND t.status='completed'),m.created_at) AS INTEGER) "
            "FROM media_assets m WHERE m.source_type='downloaded'");
}

// Index n migrates version n to n+1. Append steps without changing released entries.
using Migration = void (*)(Database &);
constexpr Migration steps[] = {create_library, native_library, bookmark_tree, download_times};
constexpr int latest = std::size(steps);

int version(Database &db) {
    const int value = db.query("PRAGMA main.user_version")[0]["user_version"];
    require(value >= 0, "Unable to open library", "database_unrecognized");
    require(value <= latest, "Update Kotolia to open this library.", "database_too_new");
    return value;
}
} // namespace

void migrate_library(Database &db) {
    if (version(db) == latest) return;
    db.exec("BEGIN IMMEDIATE");
    try {
        // Another connection may have completed the upgrade while we waited.
        int current = version(db);
        if (current < latest) {
            for (; current < latest; ++current) {
                steps[current](db);
                db.exec(("PRAGMA main.user_version=" + std::to_string(current + 1)).c_str());
            }
            // Foreign-key checks alone cannot detect missing empty tables.
            db.query("SELECT m.local_path,r.id,u.raw_text,p.position,s.id,e.episode,b.url,f.parent_id,a.folder_id "
                     "FROM media_assets m,transcription_runs r,transcript_utterances u,native_progress p,"
                     "native_series s,native_episodes e,browser_bookmarks b,bookmark_folders f,"
                     "bookmark_membership a LIMIT 0");
            require(db.query("PRAGMA main.quick_check(1)")[0]["quick_check"] == "ok" &&
                    db.query("SELECT 1 FROM pragma_foreign_key_check LIMIT 1").empty(),
                    "Unable to open library", "database_integrity_failed");
        }
        db.exec("COMMIT");
    } catch (...) {
        // SQLite may already have rolled back on an I/O error.
        try { db.exec("ROLLBACK"); } catch (...) {}
        throw;
    }
}
} // namespace kt
