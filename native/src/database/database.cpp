#include "database.hpp"
#include "migrations.hpp"
#include "sqlite3.h"
#include "sqlite-vec.h"
#include <memory>
#include <mutex>
#include <sys/stat.h>
#ifdef __APPLE__
#include <TargetConditionals.h>
#endif

namespace kt {
Database::Database(const string &path, bool privateVoicesReady, VectorModule vectors) {
    if (sqlite3_open_v2(path.c_str(), &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nullptr) !=
        SQLITE_OK) {
        sqlite3_close(db);
        throw Failure("database_open_failed", "Unable to open library");
    }
    sqlite3_busy_timeout(db, 5000);
#if !defined(__ANDROID__)
    const auto voiceFile = path.substr(0, path.find_last_of('/') + 1) + "voices/voiceprints.sqlite";
#if defined(__APPLE__) && TARGET_OS_IPHONE
    // Never place embeddings in a backed-up library on an iOS device.
    privateVoiceFile = voiceFile;
#else
    // A host test may explicitly opt into private storage. Once present,
    // never redirect its writes into the main library on a failed launch.
    struct stat info{};
    if (privateVoicesReady || (path != ":memory:" && !lstat(voiceFile.c_str(), &info)))
        privateVoiceFile = voiceFile;
#endif
#endif
    if ((privateVoices() && !privateVoicesReady) || vectors == VectorModule::Unavailable) return;
    // Register on this connection only. Dynamic extension loading stays disabled.
    char *error = nullptr;
    vectorsAvailable = sqlite3_vec_init(db, &error, nullptr) == SQLITE_OK;
    sqlite3_free(error);
}
Database::~Database() { sqlite3_close(db); }
void Database::exec(const char *sql) {
    if (sqlite3_exec(db, sql, nullptr, nullptr, nullptr) != SQLITE_OK)
        throw Failure("database_failure", sqlite3_errmsg(db));
}
J Database::query(const char *sql, Bindings params) {
    sqlite3_stmt *raw = nullptr;
    if (sqlite3_prepare_v2(db, sql, -1, &raw, nullptr) != SQLITE_OK)
        throw Failure("database_failure", sqlite3_errmsg(db));
    std::unique_ptr<sqlite3_stmt, decltype(&sqlite3_finalize)> stmt(raw, sqlite3_finalize);
    int index = 0;
    for (const auto &p : params) {
        ++index;
        if (p.is_null())
            sqlite3_bind_null(raw, index);
        else if (p.is_number_integer())
            sqlite3_bind_int64(raw, index, p.get<int64_t>());
        else if (p.is_binary()) {
            auto &bytes = p.get_binary();
            sqlite3_bind_blob64(raw, index, bytes.data(), bytes.size(), SQLITE_TRANSIENT);
        } else {
            auto text = p.get<string>();
            sqlite3_bind_text(raw, index, text.data(), int(text.size()), SQLITE_TRANSIENT);
        }
    }
    J rows = J::array();
    for (;;) {
        int status = sqlite3_step(raw);
        if (status == SQLITE_DONE)
            break;
        if (status != SQLITE_ROW)
            throw Failure("database_failure", sqlite3_errmsg(db));
        J row = J::object();
        for (int i = 0; i < sqlite3_column_count(raw); ++i) {
            string key = sqlite3_column_name(raw, i);
            int type = sqlite3_column_type(raw, i);
            if (type == SQLITE_INTEGER)
                row[key] = sqlite3_column_int64(raw, i);
            else if (type == SQLITE_NULL)
                row[key] = nullptr;
            else if (type == SQLITE_BLOB) {
                auto *data = static_cast<const uint8_t *>(sqlite3_column_blob(raw, i));
                row[key] = data ? J::binary(std::vector<uint8_t>(data, data + sqlite3_column_bytes(raw, i)))
                                : J::binary({});
            }
            else
                row[key] = reinterpret_cast<const char *>(sqlite3_column_text(raw, i));
        }
        rows.push_back(std::move(row));
    }
    return rows;
}
string Database::uuid() { return query("select lower(hex(randomblob(16))) as id")[0]["id"]; }
void Database::init() {
    exec("PRAGMA foreign_keys=ON;");
    static std::mutex init;
    std::lock_guard lock(init);
    migrate_library(*this);
    if (!voiceStoreConfigured) {
        initVoiceStore();
        voiceStoreConfigured = true;
    }
}
} // namespace kt
