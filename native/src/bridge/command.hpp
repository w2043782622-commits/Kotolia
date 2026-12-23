#pragma once
#include "database/database.hpp"
#include "work.hpp"

namespace kt {
bool valid_path(const string &path);
bool web(const string &url);
bool media_source(const string &url);
string stableUrl(const string &url);
void rememberLink(const string &key, const string &url);
void restoreLinks(J &items, const string &prefix);
J model_packs(const J &models);
void retire_models(const string &root, Database &db);
J resume_plan(Database &db, const J &q);
J plan_playlist(const J &request);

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

struct CaptionTask {
    Database &db;
    const string &root;
    const J &q;
    const MediaInput &source;
    const J &media;
    const string &id;
    string run, tr, target;
    Work &work;
    Job &job;
    bool recordedFallback = false;
    J sql(const char *statement, Bindings args = {}) { return db.query(statement, args); }
    void recordFallback();
    J playback();
    J regenerate(const string &file);
    J recognize();
    J translate_text();
};
string prompt_version(const J &request, string base);
} // namespace kt
