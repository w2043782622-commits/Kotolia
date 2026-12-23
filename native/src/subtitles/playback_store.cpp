#include "playback_store.hpp"
#include "models/catalog.hpp"
#include "models/install.hpp"
#include "job.hpp"
#include "versions.hpp"
#include "speaker_session.hpp"

namespace kt {
// Store timing only. Playlist URLs, keys and signed requests stay out of SQLite.
J resume_plan(Database &db, const J &q) {
    if (db.query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='native_vod_plans'").empty())
        return J::object();
    auto rows = db.query("SELECT p.ends,p.bytes,p.preview,r.engine_config_json,m.source_type FROM native_vod_plans p "
                         "JOIN transcription_runs r ON r.id=p.run_id JOIN media_assets m ON m.id=r.media_id "
                         "WHERE r.id=? AND m.id=? AND r.status='partial'",
                         {str(q, "run"), str(q, "id")});
    if (rows.empty()) return J::object();
    auto ends = J::parse(str(rows[0], "ends"), nullptr, false);
    auto config = J::parse(str(rows[0], "engine_config_json"), nullptr, false);
    // Signed HLS segment URLs can change on each visit. Require the same media
    // row and every timestamp. Direct byte-range files also need their validator
    // unless the loopback cache replaced it.
    if (q.contains("windowEnds")) {
        if ((rows[0]["bytes"] != 0 && !q.value("preview", false) && rows[0]["preview"] == 0) ||
            rows[0]["bytes"] != q.value("rangeLength", 0LL) || ends != q["windowEnds"] ||
            !config.is_object() || config.value("watch", true)) return J::object();
        return {{"fingerprint", config.at("vod1")}};
    }
    if (str(rows[0], "source_type") != "downloaded") return J::object();
    auto duration = q.value("duration", 0LL);
    if (!ends.is_array() || ends.empty() || ends.size() > 20000 || duration <= 0 ||
        !config.is_object() || config.value("watch", true)) return J::object();
    J windows = J::array();
    int64_t start = 0;
    for (const auto &end : ends) {
        if (!end.is_number_integer() || end <= start || end > 86400000 || start >= duration)
            return J::object();
        windows.push_back({{"anchor", start}, {"end", end}});
        start = end.get<int64_t>();
    }
    // The muxed end may differ from EXTINF sums. Only allow bounded tail
    // drift for long HLS streams or previews of the same library row. Keep every anchor.
    const auto tolerance = rows[0]["preview"] == 1 || rows[0]["bytes"] == 0
        ? std::clamp<int64_t>(start / 1000, 1000, 3000) : 1000;
    if (std::abs(start - duration) > tolerance) return J::object();
    windows.back()["end"] = duration;
    return {{"windows", windows}, {"fingerprint", config.at("vod1")}, {"fromStream", true}};
}

string PlaybackStore::recognitionConfig() const {
    const auto &q = options.q;
    // Audio recognition is independent of the translation settings. Starting playback
    // during recognition must not restart ASR or duplicate the source timeline.
    const bool localCuts = options.local && !q.value("fromStream", false);
    J settings = {{"vod1", options.fingerprint}, {"watch", localCuts}, {"quietCuts", localCuts},
                  {"language", str(q, "language")}, {"vadRevision", vad_model(q)["revision"]}};
    if (!str(q, "edition").empty()) settings["edition"] = str(q, "edition");
    const auto &defaults = catalog()["defaults"];
    if (options.people) {
        settings["diarizationRevision"] = model(defaults.at("diarizationId"))["revision"];
        if (options.overlapOnly) settings["overlapOnly"] = true;
        else settings["speakerTrackingVersion"] = 1;
        if (options.separate) {
            settings["separationRevision"] = model(defaults.at("separationId"))["revision"];
            settings["separationVersion"] = options.overlapOnly ? 5 : 4;
        }
    }
    return settings.dump();
}

void PlaybackStore::storePlan() {
    const auto &q = options.q;
    if (q.contains("windowEnds") && q.at("windowEnds").is_array() &&
        int(q.at("windowEnds").size()) == options.windows &&
        std::all_of(q.at("windowEnds").begin(), q.at("windowEnds").end(),
                    [](const J &end) { return end.is_number_integer(); })) {
        db.exec("CREATE TABLE IF NOT EXISTS native_vod_plans("
                "run_id TEXT PRIMARY KEY REFERENCES transcription_runs(id) ON DELETE CASCADE,"
                "ends TEXT NOT NULL, bytes INTEGER NOT NULL, preview INTEGER NOT NULL)");
        sql("INSERT OR IGNORE INTO native_vod_plans(run_id,ends,bytes,preview) VALUES(?,?,?,?)",
            {run, q.at("windowEnds").dump(), q.value("rangeLength", 0LL), q.value("preview", false) ? 1 : 0});
    }
}

void PlaybackStore::chooseTranslation() {
    if (llm.empty()) return;
    if (options.q.value("explicit", false)) resume_translation(db, run);
    if (translation_paused(db, run)) {
        llm.clear();
        return;
    }
    auto selection = sql("SELECT translated FROM native_progress WHERE media_id=?", {id});
    tr = compatible_translation(db, run, llm, model(llm).at("revision"), options.style, target, options.version,
                                selection.empty() ? "" : str(selection[0], "translated"));
    if (tr.empty()) {
        tr = db.uuid();
        sql("INSERT INTO translation_runs(id,transcription_run_id,llm_model_id,llm_model_revision,"
            "target_lang,prompt_style,prompt_version,status) VALUES(?,?,?,?,?,?,?,'partial')",
            {tr, run, llm, model(llm)["revision"], target, options.style, options.version});
    }
}

// A window is complete only for the chosen translation, even when ASR is cached.
std::optional<J> PlaybackStore::cachedResult() {
    auto completed = sql(
        "SELECT start_ms AS anchor FROM native_vod_windows WHERE run_id=? AND start_ms NOT IN ("
        "SELECT c.anchor FROM native_vod_cues c JOIN transcript_utterances u ON u.id=c.utterance_id "
        "LEFT JOIN translated_utterances t ON t.utterance_id=u.id AND t.translation_run_id=? "
        "WHERE u.run_id=? AND ?<>'' AND t.id IS NULL)", {run, tr, run, tr});
    for (const auto &window : completed) {
        if (window["anchor"] != options.anchor) continue;
        if (int(completed.size()) == options.windows) {
            sql("UPDATE transcription_runs SET status='done' WHERE id=?", {run});
            if (!tr.empty()) sql("UPDATE translation_runs SET status='done' WHERE id=?", {tr});
        }
        return J{{"cached", true}, {"completed", completed}};
    }
    return std::nullopt;
}

std::optional<J> PlaybackStore::prepare(const string &root) {
    run.clear();
    tr.clear();
    if (!options.vod) {
        // Live runs are inserted only when the first cue arrives.
        run = db.uuid();
        tr = llm.empty() ? "" : db.uuid();
        return std::nullopt;
    }
    const auto &asr = options.asr;
    require(options.windows > 0 && options.windows <= 20000 && options.anchor >= 0, "Invalid playback interval");
    db.exec("CREATE TABLE IF NOT EXISTS native_vod_windows("
            "run_id TEXT NOT NULL REFERENCES transcription_runs(id) ON DELETE CASCADE,"
            "start_ms INTEGER NOT NULL, PRIMARY KEY(run_id,start_ms))");
    db.exec("CREATE TABLE IF NOT EXISTS native_vod_cues("
            "utterance_id INTEGER PRIMARY KEY REFERENCES transcript_utterances(id) ON DELETE CASCADE,"
            "anchor INTEGER NOT NULL)");
    const auto config = recognitionConfig();
    const auto &defaults = catalog()["defaults"];
    auto hit = sql("SELECT id FROM transcription_runs WHERE media_id=? AND asr_model_id=? "
                   "AND asr_model_revision=? AND engine_config_json=? LIMIT 1",
                   {id, asr, model(asr)["revision"], config});
    if (!hit.empty())
        haveAudio = !sql("SELECT 1 FROM native_vod_windows WHERE run_id=? AND start_ms=?",
                         {hit[0]["id"], options.anchor}).empty();
    if (!haveAudio && options.people && options.separate)
        require(ready(root, model(defaults.at("separationId"))),
                "Download the voice separation model first.");
    db.exec("BEGIN IMMEDIATE");
    if (hit.empty()) {
        run = db.uuid();
        sql("INSERT INTO transcription_runs(id,media_id,asr_model_id,asr_model_revision,"
            "engine_config_json,diarization_model_id,status) VALUES(?,?,?,?,?,?,'partial')",
            {run, id, asr, model(asr)["revision"], config, options.people ? defaults.at("diarizationId") : J(nullptr)});
    } else
        run = str(hit[0], "id");
    storePlan();
    chooseTranslation();
    db.choose(id, run, tr);
    db.exec("COMMIT");
    if (haveAudio) {
        if (auto hit = cachedResult()) return hit;
    }
    seq = sql("SELECT COALESCE(max(seq_index),-1)+1 AS n FROM transcript_utterances WHERE run_id=?",
              {run})[0]["n"].get<int>();
    return std::nullopt;
}

bool PlaybackStore::untouched(int64_t at) {
    // An interrupted decoder can leave cues without a completed window marker.
    return sql("SELECT 1 FROM native_vod_cues c JOIN transcript_utterances u ON u.id=c.utterance_id "
               "WHERE u.run_id=? AND c.anchor=? LIMIT 1", {run, at}).empty() &&
           sql("SELECT 1 FROM native_vod_windows WHERE run_id=? AND start_ms=?", {run, at}).empty();
}

J PlaybackStore::previousRows() {
    if (!options.vod || options.context <= 0) return J::array();
    auto history = sql(
        "SELECT u.start_ms AS start,u.end_ms AS end,u.raw_text AS text FROM transcript_utterances u "
        "JOIN native_vod_cues c ON c.utterance_id=u.id "
        "WHERE u.run_id=? AND c.anchor<? ORDER BY u.start_ms DESC LIMIT ?",
        {run, options.anchor, options.context});
    std::reverse(history.begin(), history.end());
    return history;
}

J PlaybackStore::windowRows() {
    return sql("SELECT u.id,u.start_ms AS start,u.end_ms AS end,u.raw_text AS text,l.lang,"
               "t.id IS NOT NULL AS cached FROM transcript_utterances u "
               "JOIN native_vod_cues c ON c.utterance_id=u.id "
               "LEFT JOIN native_cue_languages l ON l.utterance_id=u.id "
               "LEFT JOIN translated_utterances t ON t.utterance_id=u.id AND t.translation_run_id=? "
               "WHERE u.run_id=? AND c.anchor=? ORDER BY u.start_ms,u.seq_index", {tr, run, options.anchor});
}

SavedCue PlaybackStore::persist(const J &row, bool translating) {
    const auto &asr = options.asr;
    if (options.vod) {
        auto prior = sql("SELECT u.id,t.id IS NOT NULL AS translated FROM transcript_utterances u "
                         "LEFT JOIN translated_utterances t ON t.utterance_id=u.id AND t.translation_run_id=? "
                         "WHERE u.run_id=? AND u.start_ms=? AND u.end_ms=? AND u.raw_text=? LIMIT 1",
                         {tr, run, row.at("start"), row.at("end"), row.at("text")});
        if (!prior.empty()) return {prior[0]["id"], prior[0]["translated"] == 1};
    }
    db.exec("BEGIN IMMEDIATE");
    if (!seq && !options.vod) {
        sql("INSERT INTO "
            "transcription_runs(id,media_id,asr_model_id,asr_model_revision,status) "
            "VALUES(?,?,?,?,'partial')",
            {run, id, asr, model(asr)["revision"]});
        if (translating)
            sql("INSERT INTO "
                "translation_runs(id,transcription_run_id,llm_model_id,llm_model_revision,"
                "target_lang,prompt_style,prompt_version,status) "
                "VALUES(?,?,?,?,?,?,?,'partial')",
                {tr, run, llm, model(llm)["revision"], target, options.style, options.version});
    }
    const auto uid = db.append(run, seq++, row);
    if (options.vod)
        sql("INSERT INTO native_vod_cues(utterance_id,anchor) VALUES(?,?)", {uid, options.anchor});
    db.choose(id, run, tr);
    db.exec("COMMIT");
    return {uid, false};
}

void PlaybackStore::saveTranslation(int64_t uid, const string &result) {
    sql("INSERT INTO "
        "translated_utterances(translation_run_id,utterance_id,translated_text) "
        "VALUES(?,?,?)",
        {tr, uid, result});
}

void PlaybackStore::commitBatch(Job &job, const SpeakerBatch &pending, int64_t anchor) {
    save_speaker_batch(db, job, id, run, seq, pending, anchor);
    require(!job.separationFailed,
            "Voices could not be separated. Mixed subtitles were kept. Check the separation model.",
            "separation_failed");
    if (anchor == options.anchor) haveAudio = true;
}

void PlaybackStore::markRecognized() {
    sql("INSERT INTO native_vod_windows(run_id,start_ms) VALUES(?,?)", {run, options.anchor});
    haveAudio = true;
}

J PlaybackStore::finish(int written, bool deferred) {
    if (options.vod) {
        db.exec("BEGIN IMMEDIATE");
        if (!haveAudio) markRecognized();
        auto count = sql("SELECT count(*) AS n FROM native_vod_windows WHERE run_id=?", {run});
        if (count[0]["n"] < options.windows) {
            db.exec("COMMIT");
            return {{"cached", false}, {"translationsWritten", written}, {"deferred", deferred}};
        }
    } else
        require(seq > 0, "No speech detected", "no_speech");
    sql("UPDATE transcription_runs SET status='done' WHERE id=?", {run});
    if (!tr.empty())
        sql("UPDATE translation_runs SET status='done' WHERE id=? AND NOT EXISTS ("
            "SELECT 1 FROM transcript_utterances u LEFT JOIN translated_utterances t "
            "ON u.id=t.utterance_id AND t.translation_run_id=? WHERE u.run_id=? AND t.id IS NULL)",
            {tr, tr, run});
    if (options.vod) {
        db.exec("COMMIT");
        return {{"cached", false}, {"translationsWritten", written}, {"deferred", deferred}};
    }
    return db.timeline(id, "", "", target);
}
} // namespace kt
