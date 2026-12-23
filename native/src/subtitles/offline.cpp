#include "models/catalog.hpp"
#include "models/install.hpp"
#include "media/links.hpp"
#include "caption_task.hpp"
#include "speaker_session.hpp"

namespace kt {
J CaptionTask::recognize() {
    auto path = str(media[0], "local_path");
    require(valid_path(path), "Invalid local file");
    auto asr = str(q, "model");
    auto settings = q;
    // Scheduling changes do not alter the saved transcript identity.
    settings.erase("pipeline");
    const auto &defaults = catalog()["defaults"];
    const bool overlapOnly = q.value("overlapOnly", false);
    const bool people = overlapOnly || q.value("speakers", false);
    // Keep legacy cache keys stable when clients explicitly pass the original VAD.
    settings.erase("vad");
    settings["vadRevision"] = vad_model(q)["revision"];
    if (people) {
        settings["diarizationRevision"] = model(defaults.at("diarizationId"))["revision"];
        if (!overlapOnly) settings["speakerTrackingVersion"] = 1;
    }
    if (overlapOnly || q.value("separate", false)) {
        require(people, "Turn on speaker identification before separating voices.");
        const auto &separator = model(defaults.at("separationId"));
        require(ready(root, separator), "Download the voice separation model first.");
        settings["separator"] = separator["id"];
        settings["separationRevision"] = separator["revision"];
        settings["separationVersion"] = overlapOnly ? 5 : 4;
    } else {
        settings.erase("separate");
    }
    auto config = settings.dump();
    auto hit = sql("SELECT id FROM transcription_runs WHERE media_id=? AND engine_config_json=? AND "
                   "status='done' AND asr_model_revision=?",
                   {id, config, model(asr)["revision"]});
    if (!hit.empty()) {
        db.choose(id, hit[0]["id"], "");
        return db.timeline(id, "", "", target);
    }
    int seq = 0;
    int64_t resumeMs = 0;
    if (people)
        hit = sql("SELECT id,processed_until_ms FROM transcription_runs WHERE media_id=? "
                  "AND engine_config_json=? AND status='partial' AND asr_model_revision=? "
                  "ORDER BY rowid DESC LIMIT 1", {id, config, model(asr)["revision"]});
    if (!hit.empty()) {
        run = hit[0].at("id");
        resumeMs = hit[0].at("processed_until_ms");
        seq = sql("SELECT coalesce(max(seq_index),-1)+1 AS n FROM transcript_utterances WHERE run_id=?",
                  {run})[0].at("n");
    } else {
        run = db.uuid();
        sql("INSERT INTO "
            "transcription_runs(id,media_id,asr_model_id,asr_model_revision,engine_config_json,"
            "diarization_model_id,status) VALUES(?,?,?,?,?,?,'partial')",
            {run, id, asr, model(asr)["revision"], config, people ? defaults.at("diarizationId") : J(nullptr)});
    }
    try {
        if (people) {
            auto session = overlapOnly ? SpeakerSession{} : speaker_session(db, run);
            session.resumeMs = resumeMs;
            session.commit = [&](const SpeakerBatch &batch) {
                save_speaker_batch(db, job, id, run, seq, batch);
                resumeMs = batch.throughMs;
            };
            transcribe(root, root + "/" + path, q, job, {}, source, &session);
        } else {
            transcribe(root, root + "/" + path, q, job, [&](const J &row) {
                db.exec("BEGIN IMMEDIATE");
                db.append(run, seq++, row);
                sql("UPDATE transcription_runs SET processed_until_ms=? WHERE id=?", {row["end"], run});
                db.choose(id, run, "");
                db.exec("COMMIT");
            }, source, nullptr);
        }
        require(seq > 0, "No speech detected", "no_speech");
        if (people) db.choose(id, run, "");
        // Keep the mixed transcript, but allow a retry after a model/runtime failure.
        if (job.separationFailed) {
            settings["separationFailed"] = true;
            sql("UPDATE transcription_runs SET status='done',engine_config_json=? WHERE id=?",
                {settings.dump(), run});
            throw std::runtime_error("Voices could not be separated. Mixed subtitles were kept. Check the separation model.");
        }
        sql("UPDATE transcription_runs SET status='done' WHERE id=?", {run});
    } catch (...) {
        if (seq == 0 && !(people && job.cancel && resumeMs > 0))
            sql("DELETE FROM transcription_runs WHERE id=?", {run});
        throw;
    }
    return db.timeline(id, "", "", target);
}
} // namespace kt
