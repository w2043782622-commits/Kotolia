#pragma once
#include "bridge/work.hpp"
#include "database/database.hpp"
#include "media/input.hpp"

namespace kt {
// One recognition or translation request with its selected version and worker.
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
} // namespace kt
