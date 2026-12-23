#include "bridge/command.hpp"
#include "playback_translation.hpp"
#include "speaker_session.hpp"
#include "versions.hpp"
#include "subtitle_language.hpp"
#include <future>

namespace kt {
namespace {
// A worker may read a local file (or pread the borrowed descriptor) but never
// owns SQLite. The caller commits a complete window only after joining it.
SpeakerBatch recognize_window(const string &root, const string &file, const J &options,
                              Job &job, const MediaInput &source, SpeakerSession &session) {
    SpeakerBatch pending;
    if (!options.value("overlapOnly", false) && !options.value("speakers", false)) {
        transcribe(root, file, options, job, [&](const J &row) { pending.rows.push_back(row); }, source, nullptr);
        job.check();
        return pending;
    }
    session.commit = [&](const SpeakerBatch &part) {
        pending.rows.insert(pending.rows.end(), part.rows.begin(), part.rows.end());
        pending.updates.insert(pending.updates.end(), part.updates.begin(), part.updates.end());
    };
    transcribe(root, file, options, job, {}, source, &session);
    job.check();
    return pending;
}
} // namespace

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

J CaptionTask::playback() {
    const bool local = q.at("op") == "watch";
    string file;
    if (local) {
        auto path = str(media[0], "local_path");
        require(valid_path(path) && !str(q, "vodKey").empty(), "Invalid local video");
        file = root + "/" + path;
    } else {
        // A background download converts the same library row between caption windows.
        const auto type = str(media[0], "source_type");
        require(type == "online_stream" || (type == "downloaded" && media_source(str(media[0], "source_url"))),
                "Select online media");
    }
    work.follow(q, !str(q, "llm").empty());
    if (q.contains("regenerate")) return regenerate(file);
    auto asr = str(q, "model"), llm = str(q, "llm");
    const auto fingerprint = str(q, "vodKey");
    const bool vod = !fingerprint.empty();
    const bool overlapOnly = vod && q.value("overlapOnly", false);
    const bool people = vod && (overlapOnly || q.value("speakers", false));
    const bool separate = overlapOnly || q.value("separate", false);
    const auto anchor = q.value("anchor", 0LL);
    const auto windows = q.value("windowCount", 0);
    const auto context = q.value("contextLines", 0);
    auto version = llm.empty() ? "v1" : prompt_version(q, vod ? "native1" : "v1");
    auto style = q.value("style", "natural");
    run.clear();
    tr.clear();
    bool haveAudio = false;
    if (vod) {
        require(windows > 0 && windows <= 20000 && anchor >= 0, "Invalid playback interval");
        db.exec("CREATE TABLE IF NOT EXISTS native_vod_windows("
                "run_id TEXT NOT NULL REFERENCES transcription_runs(id) ON DELETE CASCADE,"
                "start_ms INTEGER NOT NULL, PRIMARY KEY(run_id,start_ms))");
        db.exec("CREATE TABLE IF NOT EXISTS native_vod_cues("
                "utterance_id INTEGER PRIMARY KEY REFERENCES transcript_utterances(id) ON DELETE CASCADE,"
                "anchor INTEGER NOT NULL)");
        // Audio recognition is independent of the translation settings. Starting playback
        // during recognition must not restart ASR or duplicate the source timeline.
        const bool localCuts = local && !q.value("fromStream", false);
        J settings = {{"vod1", fingerprint}, {"watch", localCuts}, {"quietCuts", localCuts},
                      {"language", str(q, "language")}, {"vadRevision", vad_model(q)["revision"]}};
        if (!str(q,"edition").empty()) settings["edition"] = str(q,"edition");
        const auto &defaults = catalog()["defaults"];
        if (people) {
            settings["diarizationRevision"] = model(defaults.at("diarizationId"))["revision"];
            if (overlapOnly) settings["overlapOnly"] = true;
            else settings["speakerTrackingVersion"] = 1;
            if (separate) {
                settings["separationRevision"] = model(defaults.at("separationId"))["revision"];
                settings["separationVersion"] = overlapOnly ? 5 : 4;
            }
        }
        const auto config = settings.dump();
        auto hit = sql("SELECT id FROM transcription_runs WHERE media_id=? AND asr_model_id=? "
                       "AND asr_model_revision=? AND engine_config_json=? LIMIT 1",
                       {id, asr, model(asr)["revision"], config});
        if (!hit.empty())
            haveAudio = !sql("SELECT 1 FROM native_vod_windows WHERE run_id=? AND start_ms=?",
                             {hit[0]["id"], anchor}).empty();
        if (!haveAudio && people && separate)
            require(ready(root, model(defaults.at("separationId"))),
                    "Download the voice separation model first.");
        db.exec("BEGIN IMMEDIATE");
        if (hit.empty()) {
            run = db.uuid();
            sql("INSERT INTO transcription_runs(id,media_id,asr_model_id,asr_model_revision,"
                "engine_config_json,diarization_model_id,status) VALUES(?,?,?,?,?,?,'partial')",
                {run, id, asr, model(asr)["revision"], config, people ? defaults.at("diarizationId") : J(nullptr)});
        } else
            run = str(hit[0], "id");
        if (q.contains("windowEnds") && q.at("windowEnds").is_array() &&
            int(q.at("windowEnds").size()) == windows &&
            std::all_of(q.at("windowEnds").begin(), q.at("windowEnds").end(),
                        [](const J &end) { return end.is_number_integer(); })) {
            db.exec("CREATE TABLE IF NOT EXISTS native_vod_plans("
                    "run_id TEXT PRIMARY KEY REFERENCES transcription_runs(id) ON DELETE CASCADE,"
                    "ends TEXT NOT NULL, bytes INTEGER NOT NULL, preview INTEGER NOT NULL)");
            sql("INSERT OR IGNORE INTO native_vod_plans(run_id,ends,bytes,preview) VALUES(?,?,?,?)",
                {run, q.at("windowEnds").dump(), q.value("rangeLength", 0LL), q.value("preview", false) ? 1 : 0});
        }
        if (!llm.empty() && q.value("explicit", false)) resume_translation(db, run);
        if (!llm.empty() && translation_paused(db, run)) llm.clear();
        if (!llm.empty()) {
            auto selection = sql("SELECT translated FROM native_progress WHERE media_id=?", {id});
            tr = compatible_translation(db, run, llm, model(llm).at("revision"), style, target, version,
                                        selection.empty() ? "" : str(selection[0], "translated"));
            if (tr.empty()) {
                tr = db.uuid();
                sql("INSERT INTO translation_runs(id,transcription_run_id,llm_model_id,llm_model_revision,"
                    "target_lang,prompt_style,prompt_version,status) VALUES(?,?,?,?,?,?,?,'partial')",
                    {tr, run, llm, model(llm)["revision"], target, style, version});
            }
        }
        db.choose(id, run, tr);
        db.exec("COMMIT");
        if (haveAudio) {
            auto completed = sql(
                "SELECT start_ms AS anchor FROM native_vod_windows WHERE run_id=? AND start_ms NOT IN ("
                "SELECT c.anchor FROM native_vod_cues c JOIN transcript_utterances u ON u.id=c.utterance_id "
                "LEFT JOIN translated_utterances t ON t.utterance_id=u.id AND t.translation_run_id=? "
                "WHERE u.run_id=? AND ?<>'' AND t.id IS NULL)", {run, tr, run, tr});
            if (std::any_of(completed.begin(), completed.end(), [&](const J &w) { return w["anchor"] == anchor; })) {
                if (int(completed.size()) == windows) {
                    sql("UPDATE transcription_runs SET status='done' WHERE id=?", {run});
                    if (!tr.empty()) sql("UPDATE translation_runs SET status='done' WHERE id=?", {tr});
                }
                return {{"cached", true}, {"completed", completed}};
            }
        }
    } else {
        run = db.uuid();
        tr = llm.empty() ? "" : db.uuid();
    }
    int seq = vod ? sql("SELECT COALESCE(max(seq_index),-1)+1 AS n FROM transcript_utterances "
                        "WHERE run_id=?",
                        {run})[0]["n"]
                        .get<int>()
                  : 0;
    // Complete the current ASR pass before launching a second decoder. Older
    // interrupted plain windows may already contain individual persisted cues.
    const auto fresh = [&](int64_t at) {
        return sql("SELECT 1 FROM native_vod_cues c JOIN transcript_utterances u ON u.id=c.utterance_id "
                   "WHERE u.run_id=? AND c.anchor=? LIMIT 1", {run, at}).empty();
    };
    const bool pipeline = local && vod && (!people || overlapOnly) && !llm.empty() &&
                          q.value("pipeline", false) && q.value("nextWindowEnd", 0LL) > 0;
    if (people && !haveAudio) {
        auto session = overlapOnly ? SpeakerSession{} : speaker_session(db, run);
        auto pending = recognize_window(root, file, q, job, source, session);
        save_speaker_batch(db, job, id, run, seq, pending, anchor);
        require(!job.separationFailed,
                "Voices could not be separated. Mixed subtitles were kept. Check the separation model.",
                "separation_failed");
        haveAudio = true;
    }
    J options = q;
    options["model"] = llm;
    options["target"] = target;
    J history = J::array();
    if (vod && context > 0) {
        history =
            sql("SELECT u.start_ms AS start,u.end_ms AS end,u.raw_text AS text FROM transcript_utterances u "
                "JOIN native_vod_cues c ON c.utterance_id=u.id "
                "WHERE u.run_id=? AND c.anchor<? ORDER BY u.start_ms DESC LIMIT ?",
                {run, anchor, context});
        std::reverse(history.begin(), history.end());
    }
    std::future<SpeakerBatch> ahead;
    const auto next = q.value("windowEnd", 0LL), end = q.value("nextWindowEnd", 0LL);
    const bool prefetch = pipeline &&
        anchor >= 0 && next > anchor && next - anchor == 30000 && end > next && end - next <= 30000 &&
        next / 30000 < windows && fresh(next) &&
        sql("SELECT 1 FROM native_vod_windows WHERE run_id=? AND start_ms=?", {run, next}).empty();
    auto launch = [&] {
        auto following = q;
        following["anchor"] = next;
        following["windowEnd"] = end;
        try {
            ahead = std::async(std::launch::async, [&, following = std::move(following)] {
                SpeakerSession session;
                return recognize_window(root, file, following, job, source, session);
            });
        } catch (const std::system_error &) {
            // Thread creation failed. The next watch request will read this window.
        }
    };
    int written = 0;
    bool deferred = false;
    auto listen = [&](Translator translator) {
        auto persist = [&](const J &row) {
            auto prior =
                vod ? sql("SELECT u.id,t.id IS NOT NULL AS translated FROM transcript_utterances u "
                          "LEFT JOIN translated_utterances t ON t.utterance_id=u.id AND "
                          "t.translation_run_id=? "
                          "WHERE u.run_id=? AND u.start_ms=? AND u.end_ms=? AND u.raw_text=? LIMIT 1",
                          {tr, run, row.at("start"), row.at("end"), row.at("text")})
                    : J::array();
            int64_t uid;
            if (prior.empty()) {
                db.exec("BEGIN IMMEDIATE");
                if (!seq && !vod) {
                    sql("INSERT INTO "
                        "transcription_runs(id,media_id,asr_model_id,asr_model_revision,status) "
                        "VALUES(?,?,?,?,'partial')",
                        {run, id, asr, model(asr)["revision"]});
                    if (translator)
                        sql("INSERT INTO "
                            "translation_runs(id,transcription_run_id,llm_model_id,llm_model_revision,"
                            "target_lang,prompt_style,prompt_version,status) "
                            "VALUES(?,?,?,?,?,?,?,'partial')",
                            {tr, run, llm, model(llm)["revision"], target, style, version});
                }
                uid = db.append(run, seq++, row);
                if (vod)
                    sql("INSERT INTO native_vod_cues(utterance_id,anchor) VALUES(?,?)", {uid, anchor});
                db.choose(id, run, tr);
                db.exec("COMMIT");
            } else
                uid = prior[0]["id"];
            return std::make_pair(uid, !prior.empty() && prior[0]["translated"] == 1);
        };
        auto translateRow = [&](const J &row, std::pair<int64_t, bool> saved, size_t index) {
            if (translator) {
                const auto [uid, translated] = saved;
                if (context > 0) options["previous"] = previous_lines(history, index, context);
                if (translated)
                    return;
                auto text = str(row, "text");
                auto result = q.value("foreignOnly", false) && already_in_target(text, target, str(row, "lang"))
                                  ? text : translator(text);
                recordFallback();
                sql("INSERT INTO "
                    "translated_utterances(translation_run_id,utterance_id,translated_text) "
                    "VALUES(?,?,?)",
                    {tr, uid, result});
                ++written;
                job.firstTranslation = true;
            }
        };
        if (!vod || !translator) {
            if (!haveAudio)
                transcribe(root, file, q, job, [&](const J &row) {
                    auto saved = persist(row);
                    if (translator) {
                        history.push_back(row);
                        translateRow(row, saved, history.size() - 1);
                        if (int(history.size()) > context) history.erase(history.begin());
                    }
                }, source, nullptr);
            return;
        }

        // Persist every source line before doing backlog work. Give the first
        // still-relevant line a fast path while audio is arriving.
        const auto previous = history.size();
        if (!haveAudio) {
            bool first = true;
            transcribe(root, file, q, job, [&](const J &row) {
                auto saved = persist(row);
                if (!first) return;
                history.push_back(row);
                if (!saved.second && row.at("end").get<int64_t>() > job.playhead.load()) {
                    first = false;
                    translateRow(row, saved, history.size() - 1);
                }
            }, source, nullptr);
            job.check();
            sql("INSERT INTO native_vod_windows(run_id,start_ms) VALUES(?,?)", {run, anchor});
            haveAudio = true;
        }
        if (prefetch) launch();
        auto rows = sql("SELECT u.id,u.start_ms AS start,u.end_ms AS end,u.raw_text AS text,l.lang,"
                        "t.id IS NOT NULL AS cached FROM transcript_utterances u "
                        "JOIN native_vod_cues c ON c.utterance_id=u.id "
                        "LEFT JOIN native_cue_languages l ON l.utterance_id=u.id "
                        "LEFT JOIN translated_utterances t ON t.utterance_id=u.id AND t.translation_run_id=? "
                        "WHERE u.run_id=? AND c.anchor=? ORDER BY u.start_ms,u.seq_index", {tr, run, anchor});
        // Context stays chronological even when dispatch order changes.
        history.erase(history.begin() + previous, history.end());
        for (const auto &row : rows) history.push_back(row);
        TranslationQueue queue(rows);
        while (queue.size()) {
            job.check();
            const auto position = job.playhead.load();
            const auto i = queue.next(position, 1).front();
            if (q.value("deferPast", false) && rows[i].at("end").get<int64_t>() <= position) {
                deferred = true;
                break;
            }
            translateRow(rows[i], {rows[i].at("id"), false}, previous + i);
        }
    };
    try {
        if (llm.empty())
            listen({});
        else
            with_translator(root, options, job, listen);
    } catch (...) {
        if (ahead.valid()) {
            job.requestCancel();
            ahead.wait();
        }
        throw;
    }
    if (ahead.valid()) {
        job.readyWindowEnd = next;
        auto pending = ahead.get();
        job.check();
        save_speaker_batch(db, job, id, run, seq, pending, next);
        require(!job.separationFailed,
                "Voices could not be separated. Mixed subtitles were kept. Check the separation model.",
                "separation_failed");
        // The next watch request still owns translation and its completion marker.
        return {{"cached", false}, {"prefetched", true}, {"deferred", deferred}};
    }
    if (vod) {
        db.exec("BEGIN IMMEDIATE");
        if (!haveAudio)
            sql("INSERT INTO native_vod_windows(run_id,start_ms) VALUES(?,?)", {run, anchor});
        auto count = sql("SELECT count(*) AS n FROM native_vod_windows WHERE run_id=?", {run});
        if (count[0]["n"] < windows) {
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
    if (vod) {
        db.exec("COMMIT");
        return {{"cached", false}, {"translationsWritten", written}, {"deferred", deferred}};
    }
    return db.timeline(id, "", "", target);
}
} // namespace kt
