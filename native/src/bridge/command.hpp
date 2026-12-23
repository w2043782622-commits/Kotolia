#pragma once
#include "database/database.hpp"
#include "media/input.hpp"

namespace kt {
// Per-call data only. A command never owns the caller's descriptor or the
// process-wide worker. Read-only and control operations do not acquire Work.
class Command {
    const string &root;
    const J &q;
    const MediaInput &source;
    Database &db;
    string op, id, path, url, title, rawUrl;
    J sql(const char *statement, Bindings args = {}) { return db.query(statement, args); }
    J state();
    J models();
    J media_command();
    J organize();
    J subtitles();
public:
    Command(const string &root, const J &q, const MediaInput &source, Database &db);
    J execute();
};
} // namespace kt
