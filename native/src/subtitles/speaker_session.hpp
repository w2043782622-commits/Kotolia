#pragma once
#include "job.hpp"
#include "inference/recognition.hpp"

namespace kt {
inline SpeakerSession speaker_session(Database &db, const string &run) {
    SpeakerSession session;
    session.known = load_voiceprints(db, run);
    // A provisional speaker might have no persisted voiceprint. Reserve its
    // ordinal as well so resuming cannot assign that label to someone else.
    session.next = db.query(
        "SELECT coalesce(max(CAST(substr(label,9) AS INTEGER)),0) AS n FROM speakers "
        "WHERE run_id=? AND label GLOB 'Speaker [0-9]*'", {run})[0].at("n");
    return session;
}

// Save the source cues, matching statistics and completed audio interval in
// one transaction, before translation can be canceled or the playhead moved.
inline void save_speaker_batch(Database &db, Job &job, const string &id, const string &run, int &seq,
                               const SpeakerBatch &batch, int64_t vodAnchor = -1) {
    job.check();
    db.exec("BEGIN IMMEDIATE");
    try {
        int next = seq;
        for (const auto &row : batch.rows) {
            job.check();
            const auto uid = db.append(run, next++, row);
            if (vodAnchor >= 0)
                db.query("INSERT INTO native_vod_cues(utterance_id,anchor) VALUES(?,?)", {uid, vodAnchor});
        }
        for (const auto &p : batch.updates) store_voiceprint(db, run, p);
        if (job.separationFailed) {
            // A mixed fallback is readable, but never a cache hit for a
            // requested split. Keep this change atomic with the checkpoint
            // even if a long manual job is stopped before its last window.
            auto current = db.query("SELECT engine_config_json FROM transcription_runs WHERE id=?", {run});
            auto settings = J::parse(str(current.at(0), "engine_config_json"));
            if (!settings.value("separationFailed", false)) {
                settings["separationFailed"] = true;
                db.query("UPDATE transcription_runs SET engine_config_json=? WHERE id=?", {settings.dump(), run});
            }
        }
        if (vodAnchor >= 0)
            db.query("INSERT INTO native_vod_windows(run_id,start_ms) VALUES(?,?)", {run, vodAnchor});
        else {
            db.query("UPDATE transcription_runs SET processed_until_ms=? WHERE id=?", {batch.throughMs, run});
            if (next > 0) db.choose(id, run, "");
        }
        job.check();
        db.exec("COMMIT");
        seq = next;
    } catch (...) {
        db.exec("ROLLBACK");
        throw;
    }
}
} // namespace kt
