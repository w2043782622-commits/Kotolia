#include "voiceprints.hpp"
#include "models/catalog.hpp"
#include <algorithm>
#include <cerrno>
#include <cmath>
#include <cstring>
#include <sys/stat.h>

namespace kt {
namespace {
// Names are derived from internal integer keys, never from model names or media.
struct Space {
    string signature;
    size_t dimensions = 0;
};

const Space &current_space() {
    static const auto space = [] {
        const auto &m = model(catalog().at("defaults").at("diarizationId"));
        for (const auto &a : m.at("artifacts")) {
            if (str(a, "role") != "speaker_embedding") continue;
            const auto dim = a.value("dimensions", 0);
            if (dim < 1 || dim > 4096) break;
            return Space{str(m,"id") + ":" + str(m,"revision") + ":" + str(a,"sha256") +
                         ":mono16k:l2:cosine:1", size_t(dim)};
        }
        return Space{};
    }();
    return space;
}

// SQL identifiers are internal constants. Different table names keep SQLite's
// unqualified TEMP trigger targets unambiguous across attached databases.
struct Tables {
    bool isolated;
    string schema, spaces, profiles;
    explicit Tables(const Database &db) : isolated(db.privateVoices()),
        schema(isolated ? "voices." : "main."), spaces(schema + "native_embedding_spaces"),
        profiles(schema + (isolated ? "private_voiceprints" : "native_voiceprints")) {}
    string vectors(int64_t key) const {
        require(key > 0, "Invalid speaker vector space");
        return (isolated ? "private_speaker_vec_" : "native_speaker_vec_") + std::to_string(key);
    }
};

void bind_cleanup(Database &db, const Tables &t, int64_t key) {
    const auto name = t.vectors(key);
    // The trigger lives only on connections that have the module. A device
    // with an unavailable vec0 can still delete captions and their media.
    db.exec(("CREATE TEMP TRIGGER IF NOT EXISTS " + name + "_cleanup AFTER DELETE ON " + t.profiles +
             " WHEN OLD.space=" + std::to_string(key) + " BEGIN DELETE FROM " + name +
             " WHERE rowid=OLD.id; END").c_str());
}

void prepare_tables(Database &db, const Tables &t) {
    const auto fk = t.isolated ? "" : " REFERENCES speakers(id) ON DELETE CASCADE";
    db.exec(("CREATE TABLE IF NOT EXISTS " + t.spaces + "("
             "id INTEGER PRIMARY KEY,signature TEXT NOT NULL,dimensions INTEGER NOT NULL,"
             "UNIQUE(signature,dimensions));"
             "CREATE TABLE IF NOT EXISTS " + t.profiles + "("
             "id INTEGER PRIMARY KEY,space INTEGER NOT NULL REFERENCES native_embedding_spaces(id),"
             "speaker_id TEXT NOT NULL" + fk + ","
             "ordinal INTEGER NOT NULL,weight INTEGER NOT NULL,samples INTEGER NOT NULL,"
             "start_ms INTEGER NOT NULL,end_ms INTEGER NOT NULL,UNIQUE(speaker_id,space))").c_str());
    // Foreign keys cannot cross SQLite files. This connection-local trigger
    // still shares the transaction of the deletion in the main database.
    if (t.isolated)
        db.exec("CREATE TEMP TRIGGER IF NOT EXISTS native_voice_owner_delete AFTER DELETE ON main.speakers "
                "BEGIN DELETE FROM private_voiceprints WHERE speaker_id=OLD.id; END");
}

void sweep_orphans(Database &db, const Tables &t) {
    db.exec("BEGIN IMMEDIATE");
    try {
        // The private profile has no cross-file foreign key. With inline
        // storage a cascade may already have removed the profile alone.
        db.exec(("DELETE FROM " + t.profiles + " WHERE speaker_id NOT IN (SELECT id FROM main.speakers)").c_str());
        const auto spaces = db.query(("SELECT id FROM " + t.spaces).c_str());
        for (const auto &space : spaces) {
            const int64_t key = space.at("id");
            db.query(("DELETE FROM " + t.schema + t.vectors(key) +
                      " WHERE rowid NOT IN (SELECT id FROM " + t.profiles + " WHERE space=?)").c_str(), {key});
        }
        db.exec("DELETE FROM main.native_voice_reap; COMMIT");
    } catch (...) {
        db.exec("ROLLBACK");
        throw;
    }
}

int64_t find_space(Database &db, const Tables &t, const Space &space) {
    auto rows = db.query(("SELECT id FROM " + t.spaces + " WHERE signature=? AND dimensions=?").c_str(),
                         {space.signature, space.dimensions});
    return rows.empty() ? 0 : rows[0].at("id").get<int64_t>();
}

int64_t create_space(Database &db, const Tables &t, const Space &space) {
    // The caller's transaction owns the new vector space and its first row.
    db.query(("INSERT OR IGNORE INTO " + t.spaces + "(signature,dimensions) VALUES(?,?)").c_str(),
             {space.signature, space.dimensions});
    auto key = find_space(db, t, space);
    auto table = t.schema + t.vectors(key);
    db.exec(("CREATE VIRTUAL TABLE IF NOT EXISTS " + table + " USING vec0(embedding float[" +
             std::to_string(space.dimensions) + "] distance_metric=cosine,chunk_size=64)").c_str());
    bind_cleanup(db, t, key);
    return key;
}

bool usable(const Voiceprint &p, size_t dimensions) {
    if (!dimensions || p.mean.size() != dimensions || p.weight <= 0 || p.samples <= 0 ||
        p.speaker < 0 || p.speaker > 1000000 || p.start < 0 || p.end < p.start) return false;
    double norm = 0;
    for (float sample : p.mean) norm += double(sample) * sample;
    return std::isfinite(norm) && norm > 1.e-12;
}
} // namespace

void Database::initVoiceStore() {
    const Tables t(*this);
    // A single bit suffices for deferred cleanup. No title, voice, label or
    // media identifier is copied back to the main file. A connection that
    // predates creation of another model space also leaves a recovery mark.
    exec("CREATE TABLE IF NOT EXISTS main.native_voice_reap(dirty INTEGER PRIMARY KEY CHECK(dirty=1));"
         "CREATE TRIGGER IF NOT EXISTS main.native_voice_defer AFTER DELETE ON speakers "
         "BEGIN INSERT OR IGNORE INTO native_voice_reap VALUES(1); END");
    if (!t.isolated) {
        // Early builds used permanent triggers. Replace only those generated
        // by this feature so deletion can work without the extension too.
        auto old = query("SELECT name FROM main.sqlite_master WHERE type='trigger' "
                         "AND tbl_name='native_voiceprints' AND name GLOB 'native_speaker_vec_*_cleanup'");
        for (const auto &trigger : old) {
            auto name = str(trigger, "name");
            auto digits = name.substr(sizeof("native_speaker_vec_") - 1);
            digits.resize(digits.size() - (sizeof("_cleanup") - 1));
            if (!digits.empty() && digits.find_first_not_of("0123456789") == string::npos)
                exec(("DROP TRIGGER IF EXISTS main." + name).c_str());
        }
    }
    if (!vectorsAvailable) return;
    bool attached = false;
    try {
        if (t.isolated) {
            struct stat info{};
            const auto directory = privateVoiceFile.substr(0, privateVoiceFile.find_last_of('/'));
            require(!lstat(directory.c_str(), &info) && S_ISDIR(info.st_mode), "Unable to open library");
            require(!lstat(privateVoiceFile.c_str(), &info) ? S_ISREG(info.st_mode) : errno == ENOENT,
                    "Unable to open library");
            query("ATTACH DATABASE ? AS voices", {privateVoiceFile});
            attached = true;
        }
        prepare_tables(*this, t);
        const auto spaces = query(("SELECT id FROM " + t.spaces).c_str());
        for (const auto &space : spaces)
            exec(("SELECT rowid FROM " + t.schema + t.vectors(space.at("id")) + " LIMIT 0").c_str());
        for (const auto &space : spaces) bind_cleanup(*this, t, space.at("id"));
        if (!query("SELECT 1 FROM main.native_voice_reap").empty()) sweep_orphans(*this, t);
    } catch (const Failure &) {
        // Do not redirect a failed private attachment to the backed-up file.
        vectorsAvailable = false;
        if (attached) exec("DROP TRIGGER IF EXISTS temp.native_voice_owner_delete; DETACH DATABASE voices");
    }
}

std::vector<Voiceprint> load_voiceprints(Database &db, const string &run) {
    std::vector<Voiceprint> voices;
    if (!db.supportsVectors()) return voices;
    const Tables t(db);
    const auto &space = current_space();
    auto key = find_space(db, t, space);
    if (!key) return voices;
    auto rows = db.query(("SELECT v.ordinal,v.weight,v.samples,v.start_ms,v.end_ms,x.embedding "
                         "FROM main.speakers s JOIN " + t.profiles + " v ON v.speaker_id=s.id JOIN " +
                         t.schema + t.vectors(key) + " x ON x.rowid=v.id "
                         "WHERE s.run_id=? AND v.space=? ORDER BY v.ordinal").c_str(), {run, key});
    for (const auto &row : rows) {
        if (!row.at("embedding").is_binary()) continue;
        const auto &data = row.at("embedding").get_binary();
        if (data.size() != space.dimensions * sizeof(float)) continue;
        Voiceprint p{row.at("ordinal"), std::vector<float>(space.dimensions), row.at("weight"),
                     row.at("samples"), row.at("start_ms"), row.at("end_ms")};
        std::memcpy(p.mean.data(), data.data(), data.size());
        if (usable(p, space.dimensions)) voices.push_back(std::move(p));
    }
    return voices;
}

void store_voiceprint(Database &db, const string &run, const Voiceprint &voice) {
    const auto &space = current_space();
    if (!db.supportsVectors() || !usable(voice, space.dimensions)) return;
    const Tables t(db);
    auto key = find_space(db, t, space);
    if (!key) key = create_space(db, t, space);
    const auto table = t.schema + t.vectors(key);
    const auto label = "Speaker " + std::to_string(voice.speaker + 1);
    auto record = db.query(
        ("INSERT INTO " + t.profiles + "(space,speaker_id,ordinal,weight,samples,start_ms,end_ms) "
        "SELECT ?,id,?,?,?,?,? FROM main.speakers WHERE run_id=? AND label=? "
        "ON CONFLICT(speaker_id,space) DO UPDATE SET weight=excluded.weight,samples=excluded.samples,"
        "start_ms=excluded.start_ms,end_ms=excluded.end_ms RETURNING id").c_str(),
        {key, voice.speaker, voice.weight, voice.samples, voice.start, voice.end, run, label});
    if (record.empty()) return;
    auto id = record[0].at("id");
    const auto *ptr = reinterpret_cast<const uint8_t *>(voice.mean.data());
    auto blob = J::binary(std::vector<uint8_t>(ptr, ptr + sizeof(float)*voice.mean.size()));
    // vec0 cannot use ordinary SQLite UPSERT clauses.
    db.query(("DELETE FROM " + table + " WHERE rowid=?").c_str(), {id});
    db.query(("INSERT INTO " + table + "(rowid,embedding) VALUES(?,?)").c_str(), {id, blob});
}

J voiceprint_usage(Database &db) {
    require(db.supportsVectors(), "Unable to complete action", "voice_storage_unavailable");
    const Tables t(db);
    // Count live float32 embeddings separately from SQLite pages reserved by
    // vec0, its shadow tables, the profile records and their indexes.
    const string schema = t.isolated ? "voices" : "main";
    const string profiles = t.isolated ? "private_voiceprints" : "native_voiceprints";
    const string vectors = t.isolated ? "private_speaker_vec_*" : "native_speaker_vec_*";
    auto query = "SELECT (SELECT coalesce(sum(s.dimensions * 4),0) FROM " + t.profiles +
                 " p JOIN " + t.spaces + " s ON s.id=p.space) AS vectorBytes,"
                 " (SELECT coalesce(sum(pgsize),0) FROM dbstat WHERE schema=? AND aggregate=1 "
                 " AND name IN (SELECT name FROM " + t.schema + "sqlite_master "
                 " WHERE tbl_name IN (?, 'native_embedding_spaces') OR tbl_name GLOB ?)) AS allocatedBytes";
    return db.query(query.c_str(), {schema, profiles, vectors}).at(0);
}

void clear_voiceprints(Database &db) {
    require(db.supportsVectors(), "Unable to complete action", "voice_storage_unavailable");
    const Tables t(db);
    db.exec("BEGIN IMMEDIATE");
    try {
        db.exec(("DELETE FROM " + t.profiles).c_str());
        // Include orphaned slots and spaces created by a concurrent connection
        // after this connection installed its per-model triggers.
        const auto spaces = db.query(("SELECT id FROM " + t.spaces).c_str());
        for (const auto &space : spaces)
            db.exec(("DELETE FROM " + t.schema + t.vectors(space.at("id"))).c_str());
        db.exec("DELETE FROM main.native_voice_members; DELETE FROM main.native_voice_reap; COMMIT");
    } catch (...) {
        db.exec("ROLLBACK");
        throw;
    }
}
} // namespace kt
