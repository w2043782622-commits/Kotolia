#include "versions.hpp"
#include "hash.hpp"
#include <algorithm>
#include <unordered_map>
#include <unordered_set>

namespace kt {
namespace {
// A user edit forks the source run. Keep the selected translation's language
// and generation settings so continuing can reuse unaffected machine lines.
J prior_version(Database &db, const string &media, const string &run, const string &tr) {
    if (tr.empty()) return J::object();
    auto version = db.query(
        "SELECT t.llm_model_id,t.llm_model_revision,t.prompt_style,t.target_lang,t.prompt_version "
        "FROM translation_runs t JOIN transcription_runs r ON t.transcription_run_id=r.id "
        "WHERE r.media_id=? AND r.id=? AND t.id=?", {media, run, tr});
    require(!version.empty(), "Select a subtitle version", "invalid_version");
    return version.front();
}

void reconcile(Database &db, const string &media, const string &run, const string &tr, J &rows) {
    require(!db.query("SELECT 1 FROM transcription_runs WHERE media_id=? AND id=?", {media,run}).empty(),
            "Select a subtitle version", "invalid_version");
    auto prior = db.query(
        "SELECT u.id,u.raw_text AS text,u.seq_index AS seq,coalesce(t.translated_text,'') AS translation,"
        "coalesce(t.is_user_edited,0) AS edited FROM transcript_utterances u "
        "LEFT JOIN translated_utterances t ON t.utterance_id=u.id AND t.translation_run_id=? "
        "WHERE u.run_id=?", {tr,run});
    std::unordered_map<int64_t, const J *> source;
    for (const auto &row : prior) source.emplace(row.at("id").get<int64_t>(), &row);
    std::unordered_set<int64_t> seen;
    for (auto &row : rows) {
        auto cue = row.value("id", int64_t(0));
        if (!cue) {
            row["edited"] = 1;
            continue;
        }
        auto hit = source.find(cue);
        require(hit != source.end() && seen.insert(cue).second,
                "Select a subtitle version", "invalid_cue");
        const J &original = *hit->second;
        const bool changedText = str(row, "text") != str(original, "text");
        const bool changedTarget = str(row, "translation") != str(original, "translation");
        row["edited"] = changedTarget ? 1 : original.at("edited").get<int>();
        if (changedText) {
            row.erase("lang");
            if (!changedTarget) row["translation"] = "";
        }
        row["originalOrder"] = original.at("seq");
    }
    // Some editors append the modified row. Keep the relative order of two
    // simultaneous speakers intact on screen and in the exported subtitle.
    std::stable_sort(rows.begin(), rows.end(), [](const J &a, const J &b) {
        if (a.at("start") != b.at("start")) return a.at("start") < b.at("start");
        return a.value("originalOrder", INT32_MAX) < b.value("originalOrder", INT32_MAX);
    });
}
} // namespace

void save_source(Database &db, const J &q, J rows, J *regenerated) {
    require(rows.is_array() && !rows.empty(), "No subtitles to save");
    const bool editing = str(q, "op") == "save";
    const auto media = str(q, "id"), parent = editing ? str(q, "run") : "";
    const auto selected = editing ? str(q, "translation") : "";
    const bool automaticTrack = str(q, "op") == "embeddedTracks" || str(q, "op") == "reuseText";
    const auto trackHash = automaticTrack ? hash_text(rows.dump()) : string{};
    // Players mark the track in use, so a run remembers the one it was read from.
    const auto trackSource = q.contains("index") ? std::to_string(q["index"].get<int>()) : str(q, "language");
    const auto trackConfig = J{{"track", trackSource}}.dump();
    db.exec("BEGIN IMMEDIATE");
    if (automaticTrack && q.value("manualTrack",false)) {
        // Extraction can outlive a later selection, even when it returns to the same run.
        if (q.contains("selectionGeneration")) {
            const auto current = db.query("SELECT coalesce((SELECT generation FROM native_selection_generations "
                                          "WHERE media_id=?),0) AS generation", {media});
            require(q["selectionGeneration"] == current.at(0).at("generation"),
                    "Select a subtitle version", "invalid_version");
        }
        auto cached = db.query("SELECT id FROM transcription_runs WHERE media_id=? AND asr_model_id='Video subtitles' "
                               "AND asr_model_revision=? LIMIT 1", {media, trackHash});
        if (!cached.empty()) {
            supersede_translation(db,media);
            db.query("UPDATE transcription_runs SET engine_config_json=? WHERE id=?", {trackConfig, cached.front()["id"]});
            db.choose(media,cached.front()["id"],"");
            db.exec("COMMIT");
            return;
        }
    }
    if (automaticTrack && !q.value("manualTrack", false) &&
        !db.query("SELECT 1 FROM transcription_runs WHERE media_id=? LIMIT 1", {media}).empty()) {
        db.exec("COMMIT");
        return;
    }
    if (regenerated) {
        auto current = db.timeline(media, "", "", str(q, "target"));
        for (const auto *key : {"run", "translation", "offset", "selectionGeneration"})
            require(current.at(key) == q.at(key), "Select a subtitle version", "invalid_version");
    }
    supersede_translation(db,media);
    auto prior = prior_version(db, media, parent, selected);
    if (!parent.empty()) reconcile(db, media, parent, selected, rows);
    auto run = db.uuid();
    db.query("INSERT INTO transcription_runs(id,media_id,asr_model_id,status,time_offset_ms) "
             "VALUES(?,?,?,'done',?)",
             {run, media, editing ? "Edited manually" : automaticTrack ? "Video subtitles" : "Imported subtitles", q.value("offset", 0)});
    if (automaticTrack)
        db.query("UPDATE transcription_runs SET asr_model_revision=?,engine_config_json=? WHERE id=?",
                 {trackHash, trackConfig, run});
    string tr;
    if (std::any_of(rows.begin(), rows.end(), [](const J &r) { return !str(r,"translation").empty(); })) {
        tr = db.uuid();
        db.query("INSERT INTO translation_runs(id,transcription_run_id,llm_model_id,llm_model_revision,"
                 "prompt_style,target_lang,prompt_version,status) VALUES(?,?,?,?,?,?,?,'partial')",
                 {tr,run,prior.value("llm_model_id","Edited manually"),prior.value("llm_model_revision","unknown"),
                  prior.value("prompt_style","natural"),prior.value("target_lang",q.value("target","zh-CN")),
                  prior.value("prompt_version","v1")});
    }
    int seq = 0;
    for (const auto &row : rows) {
        auto uid = db.append(run, seq++, row, tr);
        if (regenerated && !row.contains("id")) regenerated->push_back({{"id", uid}});
    }
    if (!tr.empty()) update_translation_status(db, tr);
    if (!parent.empty())
        db.query("INSERT INTO native_translation_pauses(run_id,original_only) SELECT ?,"
                 "CASE WHEN ?='' THEN original_only ELSE 0 END FROM native_translation_pauses WHERE run_id=?",
                 {run,tr,parent});
    db.choose(media, run, tr);
    db.exec("COMMIT");
}
} // namespace kt
