#pragma once
#include "caption_task.hpp"
#include "versions.hpp"
#include <optional>

namespace kt {
struct SpeakerBatch;

J resume_plan(Database &db, const J &q);

struct PlaybackOptions {
    const J &q;
    bool local;
    string asr = str(q, "model");
    string llm = str(q, "llm");
    string fingerprint = str(q, "vodKey");
    bool vod = !fingerprint.empty();
    bool overlapOnly = vod && q.value("overlapOnly", false);
    bool people = vod && (overlapOnly || q.value("speakers", false));
    bool separate = overlapOnly || q.value("separate", false);
    int64_t anchor = q.value("anchor", 0LL);
    int windows = q.value("windowCount", 0);
    int context = q.value("contextLines", 0);
    string version = llm.empty() ? "v1" : prompt_version(q, vod ? "native1" : "v1");
    string style = q.value("style", "natural");
};

struct SavedCue {
    int64_t id;
    bool translated;
};

// One call owns the database connection. No prefetch thread accesses this object.
class PlaybackStore {
    Database &db;
    const PlaybackOptions &options;
    const string &id, &target;
    string &run, &tr;
    string llm;
    bool haveAudio = false;
    int seq = 0;

    J sql(const char *statement, Bindings args = {}) { return db.query(statement, args); }
    string recognitionConfig() const;
    void storePlan();
    void chooseTranslation();
    std::optional<J> cachedResult();

public:
    PlaybackStore(CaptionTask &task, const PlaybackOptions &settings)
        : db(task.db), options(settings), id(task.id), target(task.target), run(task.run),
          tr(task.tr), llm(settings.llm) {}

    const string &translationModel() const { return llm; }
    bool recognized() const { return haveAudio; }
    void commitBatch(Job &job, const SpeakerBatch &pending, int64_t anchor);
    std::optional<J> prepare(const string &root);
    bool untouched(int64_t at);
    J previousRows();
    J windowRows();
    SavedCue persist(const J &row, bool translating);
    void saveTranslation(int64_t uid, const string &result);
    void markRecognized();
    J finish(int written, bool deferred);
};
} // namespace kt
