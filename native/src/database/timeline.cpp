#include "database.hpp"
#include "sqlite3.h"
#include "subtitle_language.hpp"

namespace kt {
J Database::timeline(const string &id, string run, string tr, const string &target) {
    const bool useSaved = run.empty() && tr.empty();
    // Load the selection before its candidates. An old list of runs must
    // never make a newly published version look as though it was deleted.
    auto choice = query("SELECT p.selected,p.translated,coalesce(g.generation,0) AS generation "
                        "FROM media_assets m LEFT JOIN native_progress p ON p.media_id=m.id "
                        "LEFT JOIN native_selection_generations g ON g.media_id=m.id WHERE m.id=?", {id});
    auto runs = query("SELECT id,asr_model_id as name,time_offset_ms as offset,status,created_at,"
                      "instr(engine_config_json,'\"vod1\":')>0 AS watch,"
                      "CASE WHEN asr_model_id='Video subtitles' AND json_valid(engine_config_json) THEN "
                      "coalesce(json_extract(engine_config_json,'$.track'),'') ELSE '' END AS track FROM "
                      "transcription_runs WHERE media_id=? ORDER BY created_at DESC,rowid DESC",
                      {id});
    if (run.empty() && !choice.empty())
        run = str(choice[0], "selected");
    auto select = [](const J &all, string &key) {
        for (const auto &r : all)
            if (r["id"] == key)
                return r;
        key = all.empty() ? "" : str(all[0], "id");
        return all.empty() ? J::object() : all[0];
    };
    auto current = select(runs, run);
    auto translations =
        query("SELECT id,llm_model_id as name,status,prompt_style,target_lang,"
              "prompt_version LIKE '%:custom1:%' AS customPrompt, "
              "prompt_version LIKE '%:metal%' AS metal, "
              "prompt_version LIKE '%:fallback' AS cpuFallback, "
              "prompt_version LIKE 'cloud1:%' AS cloud, "
              "CASE WHEN instr(prompt_version,':ctx')>0 THEN "
              "CAST(substr(prompt_version,instr(prompt_version,':ctx')+4) AS INTEGER) ELSE 0 END AS contextLines, "
              "CASE WHEN prompt_version LIKE '%:metal%' THEN 'metal' "
              "WHEN prompt_version LIKE '%:vulkan%' THEN 'vulkan' "
              "WHEN prompt_version LIKE '%:opencl%' THEN 'opencl' "
              "WHEN prompt_version LIKE '%:hexagon%' THEN 'hexagon' ELSE 'cpu' END AS requestedBackend "
              "FROM translation_runs "
              "WHERE transcription_run_id=? AND NOT (status='pending' AND prompt_version LIKE 'pending-line:%') "
              "ORDER BY created_at DESC,rowid DESC",
              {run});
    auto hold = query("SELECT original_only FROM native_translation_pauses WHERE run_id=?", {run});
    const bool originalOnly = tr.empty() && !hold.empty() && hold[0]["original_only"] == 1;
    if (tr.empty() && !choice.empty() && !originalOnly)
        tr = str(choice[0], "translated");
    auto selectedVersion = originalOnly ? J::object() : select(translations, tr);
    // Older libraries can point at a deleted version. Persist the fallback
    // shown to the user without racing a newer selection or seek update.
    const auto savedRun = choice.empty() ? "" : str(choice[0], "selected");
    const auto savedTranslation = choice.empty() ? "" : str(choice[0], "translated");
    if (useSaved && (savedRun != run || savedTranslation != tr)) {
        query("INSERT INTO native_progress(media_id,selected,translated) "
              "SELECT id,?,? FROM media_assets WHERE id=? AND "
              "(?='' OR EXISTS(SELECT 1 FROM transcription_runs WHERE media_id=? AND id=?)) AND "
              "(?='' OR EXISTS(SELECT 1 FROM translation_runs WHERE transcription_run_id=? AND id=?)) "
              "ON CONFLICT(media_id) DO UPDATE SET selected=excluded.selected,translated=excluded.translated "
              "WHERE coalesce(native_progress.selected,'')=? AND coalesce(native_progress.translated,'')=?",
              {run,tr,id,run,id,run,tr,run,tr,savedRun,savedTranslation});
    }
    auto rows = query(R"(SELECT u.id,u.start_ms AS start,u.end_ms AS end,u.raw_text AS text,
        coalesce(t.translated_text,'') AS translation,coalesce(s.custom_name,s.label,'') AS speaker,l.lang,
        coalesce(t.is_user_edited,0) AS edited,h.cue IS NOT NULL AS canUndo,
        coalesce(s.color_hex,'#5E8BFF') AS color,u.is_overlapped AS overlap
        FROM transcript_utterances u LEFT JOIN speakers s ON s.id=u.speaker_id
        LEFT JOIN native_cue_languages l ON l.utterance_id=u.id
        LEFT JOIN translated_utterances t ON t.utterance_id=u.id AND t.translation_run_id=?
        LEFT JOIN native_translation_undo h ON h.cue=u.id AND h.version=?
        WHERE u.run_id=? ORDER BY u.start_ms,u.seq_index)",
                      {tr, tr, run});
    // Keep silence inside completed recognition windows. Older runs and imported
    // captions have cue timing only. Never bridge unprocessed gaps after a seek.
    J recognized = J::array();
    int64_t recognizedMs = 0, plannedMs = 0;
    std::vector<std::pair<int64_t, int64_t>> spans;
    if (current.value("watch", 0) &&
        !query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='native_vod_plans'").empty()) {
        auto plan = query("SELECT ends FROM native_vod_plans WHERE run_id=?", {run});
        if (!plan.empty()) {
            auto ends = J::parse(str(plan[0], "ends"), nullptr, false);
            auto completed = query("SELECT start_ms FROM native_vod_windows WHERE run_id=? ORDER BY start_ms", {run});
            if (ends.is_array() && !ends.empty() && ends.back().is_number_integer())
                plannedMs = ends.back().get<int64_t>();
            size_t index = 0;
            int64_t start = 0;
            for (const auto &end : ends) {
                if (index == completed.size() || !end.is_number_integer() || end <= start) break;
                if (completed[index]["start_ms"] == start) {
                    recognized.push_back({{"anchor", start}, {"end", end}});
                    recognizedMs += end.get<int64_t>() - start;
                    spans.emplace_back(start, end.get<int64_t>());
                    ++index;
                }
                start = end.get<int64_t>();
            }
        }
    }
    for (const auto &row : rows)
        spans.emplace_back(row["start"].get<int64_t>(), row["end"].get<int64_t>());
    std::sort(spans.begin(), spans.end());
    J captionRanges = J::array();
    const auto shift = current.value("offset", 0LL);
    for (auto [start, end] : spans) {
        if (end + shift <= 0) continue;
        if (captionRanges.empty() || captionRanges.back()["end"] < start + shift)
            captionRanges.push_back({{"start", std::max<int64_t>(0, start + shift)}, {"end", end + shift}});
        else if (captionRanges.back()["end"] < end + shift)
            captionRanges.back()["end"] = end + shift;
    }
    const bool unfinished = str(current, "status") == "partial";
    const bool needsAudio = run.empty() || unfinished;
    const bool otherTarget = str(selectedVersion, "target_lang") != target;
    size_t required = 0, translated = 0;
    for (const auto &row : rows) {
        if (carries_target(str(row, "text"), target, str(row, "lang"))) continue;
        ++required;
        if (!otherTarget && !str(row, "translation").empty()) ++translated;
    }
    const bool missingText = translated < required;
    string watchLanguage, edition;
    bool watchSplit = false;
    if (unfinished && current.value("watch", 0)) {
        auto config = query("SELECT engine_config_json FROM transcription_runs WHERE id=?", {run});
        if (!config.empty()) {
            auto options = J::parse(str(config[0], "engine_config_json"), nullptr, false);
            watchLanguage = str(options, "language");
            edition = str(options, "edition");
            watchSplit = options.value("overlapOnly", false);
        }
    }
    return {{"runs", runs},
            {"selectionGeneration", choice.empty() ? 0 : choice[0].value("generation", int64_t(0))},
            {"watchLanguage", watchLanguage}, {"edition", edition}, {"watchSplit", watchSplit},
            {"watch", current.value("watch", 0) == 1 && unfinished},
            {"needsTranslation", missingText},
            {"translationPaused", !hold.empty()},
            {"translated", translated}, {"required", required},
            {"playbackAction", needsAudio ? "watch" : missingText && hold.empty() ? "translate" : "none"},
            {"versions", translations},
            {"run", run},
            {"translation", tr},
            {"offset", current.value("offset", 0)},
            {"recognizedWindows", unfinished ? std::move(recognized) : J::array()},
            {"recognizedMs", recognizedMs}, {"plannedMs", plannedMs},
            {"captionRanges", std::move(captionRanges)},
            {"rows", rows}};
}
void Database::choose(const string &media, const string &run, const string &tr) {
    query("INSERT INTO native_progress(media_id,selected,translated) VALUES(?,?,?) ON CONFLICT(media_id) "
          "DO UPDATE SET selected=excluded.selected,translated=CASE "
          "WHEN excluded.translated='' AND native_progress.selected=excluded.selected "
          "THEN native_progress.translated ELSE excluded.translated END",
          {media, run, tr});
}
int64_t Database::append(const string &run, int seq, const J &row, const string &tr) {
    int64_t start = row.at("start"), end = row.at("end");
    require(start >= 0 && end > start && end < INT64_MAX / 2 && !str(row, "text").empty(),
            "Check the subtitle text and timing.", "invalid_cue");
    string speaker = str(row, "speaker");
    J sid = nullptr;
    if (!speaker.empty()) {
        sid = run + "-" + speaker;
        query("INSERT OR IGNORE INTO speakers(id,run_id,label,color_hex) VALUES(?,?,?,?)",
              {sid, run, speaker, row.value("color", "#5E8BFF")});
        query("INSERT INTO speaker_activity_intervals(run_id,speaker_id,start_ms,end_ms) VALUES(?,?,?,?)",
              {run, sid, start, end});
    }
    query("INSERT INTO "
          "transcript_utterances(run_id,seq_index,start_ms,end_ms,raw_text,speaker_id,is_overlapped) "
          "VALUES(?,?,?,?,?,?,?)",
          {run, seq, start, end, row.at("text"), sid, row.value("overlap", 0)});
    auto uid = sqlite3_last_insert_rowid(db);
    if (!str(row, "lang").empty())
        query("INSERT INTO native_cue_languages(utterance_id,lang) VALUES(?,?)", {uid, row["lang"]});
    if (!tr.empty() && !str(row, "translation").empty())
        query("INSERT INTO "
              "translated_utterances(translation_run_id,utterance_id,translated_text,is_user_edited) "
              "VALUES(?,?,?,?)",
              {tr, uid, row["translation"], row.value("edited", 1) ? 1 : 0});
    return uid;
}
} // namespace kt
