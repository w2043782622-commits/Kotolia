#include "versions.hpp"
#include "subtitle_language.hpp"

namespace kt {
namespace {
void validate_run(Database &db, const string &media, const string &run) {
    require(!db.query("SELECT 1 FROM transcription_runs WHERE media_id=? AND id=?", {media, run}).empty(),
            "Select a subtitle version", "invalid_version");
}

void validate_cue(Database &db, const string &run, int64_t cue) {
    require(cue > 0 && !db.query("SELECT 1 FROM transcript_utterances WHERE run_id=? AND id=?",
                                 {run, cue}).empty(), "Select a subtitle version", "invalid_cue");
}

void pause(Database &db, const string &run, bool originalOnly) {
    db.query("INSERT OR REPLACE INTO native_translation_pauses(run_id,original_only) VALUES(?,?)",
             {run, originalOnly ? 1 : 0});
}

void after_correction(Database &db, const string &run, const string &version) {
    // Correcting one line must not silently retranslate other cleared lines.
    if (!translation_paused(db, run)) return;
    auto missing = db.query("SELECT 1 FROM native_translation_undo h WHERE h.version=? "
                            "AND NOT EXISTS (SELECT 1 FROM translated_utterances t "
                            "WHERE t.translation_run_id=h.version AND t.utterance_id=h.cue) LIMIT 1",
                            {version});
    if (missing.empty()) resume_translation(db, run);
    else pause(db, run, false);
}
} // namespace

bool translation_paused(Database &db, const string &run) {
    return !db.query("SELECT 1 FROM native_translation_pauses WHERE run_id=?", {run}).empty();
}

// Distinguish user actions from background window commits. A plan may have
// been queued on a platform worker before the user cleared or changed versions.
void supersede_translation(Database &db, const string &media) {
    db.query("INSERT INTO native_selection_generations(media_id,generation) VALUES(?,1) "
             "ON CONFLICT(media_id) DO UPDATE SET generation=generation+1", {media});
    db.query("DELETE FROM native_cloud_sessions WHERE media_id=?", {media});
}

void resume_translation(Database &db, const string &run) {
    db.query("DELETE FROM native_translation_pauses WHERE run_id=?", {run});
}

void update_translation_status(Database &db, const string &tr) {
    db.query("UPDATE translation_runs SET status=CASE WHEN EXISTS ("
             "SELECT 1 FROM transcript_utterances u WHERE u.run_id=translation_runs.transcription_run_id "
             "AND NOT EXISTS(SELECT 1 FROM translated_utterances t WHERE "
             "t.utterance_id=u.id AND t.translation_run_id=translation_runs.id)) "
             "THEN 'partial' ELSE 'done' END WHERE id=?", {tr});
}

string compatible_translation(Database &db, const string &run, const string &model,
                              const string &revision, const string &style, const string &target,
                              const string &prompt, const string &selected) {
    auto content = [](string value) {
        if (value.size() >= 9 && value.compare(value.size() - 9, 9, ":fallback") == 0)
            value.resize(value.size() - 9);
        if (value.rfind("native1:", 0) == 0) {
            for (const string tag : {":hexagon", ":opencl", ":vulkan", ":metal"}) {
                auto index = value.find(tag + ":");
                if (index != string::npos) value.erase(index, tag.size());
            }
        }
        return value;
    };
    const auto expected = content(prompt);
    auto candidates = db.query(
        "SELECT id,prompt_version FROM translation_runs WHERE transcription_run_id=? AND llm_model_id=? "
        "AND llm_model_revision=? AND prompt_style=? AND target_lang=? AND status<>'pending' "
        "ORDER BY (id=?) DESC,(prompt_version IN (?,?)) DESC,rowid DESC",
        {run, model, revision, style, target, selected, prompt, prompt + ":fallback"});
    for (const auto &row : candidates)
        if (content(str(row, "prompt_version")) == expected) return str(row, "id");
    return {};
}

TranslationPlan prepare_version(Database &db, const J &q, const string &revision, const string &prompt) {
    TranslationPlan plan;
    const auto run = str(q,"run"), id = str(q,"id"), name = str(q,"model");
    const auto style = q.value("style","natural"), target = q.value("target","zh-CN");
    const auto mode = q.value("mode","continue");
    const auto selected = str(q, "translation");
    validate_run(db, id, run);
    require(mode == "continue" || mode == "all" || mode == "line", "Select a subtitle version", "invalid_version");
    if (str(q,"op") == "translate") supersede_translation(db,id);
    else db.query("DELETE FROM native_cloud_sessions WHERE media_id=?", {id});
    // Line-only attempts have no prior version when the source is new. An
    // interrupted first attempt must never appear as an empty user version.
    db.query("DELETE FROM translation_runs WHERE transcription_run_id=? "
             "AND status='pending' AND prompt_version LIKE 'pending-line:%'", {run});
    if (mode == "line") {
        plan.cue = q.at("cue").get<int64_t>();
        validate_cue(db, run, plan.cue);
        // An explicit single-line correction is an override in the displayed
        // version. Never silently mix different target languages.
        if (!selected.empty() && !db.query(
                "SELECT 1 FROM translation_runs WHERE id=? AND transcription_run_id=? AND target_lang=?",
                {selected, run, target}).empty()) plan.version = selected;
    }
    // A correction belongs only to the displayed translation. Looking up a
    // compatible older version after clearing would modify and reveal it.
    const bool fromOriginal = selected.empty() && translation_paused(db, run);
    if (mode == "continue" && !fromOriginal) {
        plan.version = compatible_translation(db, run, name, revision, style, target, prompt, selected);
    }
    auto &tr = plan.version;
    const bool creating = tr.empty();
    if (tr.empty()) {
        tr = db.uuid();
        db.query("INSERT INTO translation_runs(id,transcription_run_id,llm_model_id,llm_model_revision,"
                 "prompt_style,target_lang,prompt_version,status) VALUES(?,?,?,?,?,?,?,?)",
                 {tr, run, name, revision, style, target, plan.cue ? "pending-line:" + prompt : prompt,
                  plan.cue ? "pending" : "partial"});
    }
    auto seed = str(q,"seed");
    if (seed.empty()) seed = selected;
    if (!seed.empty() && seed != tr && q.value("preserveEdits", true)) {
        // Continue on an edited source means fill holes, even if the user
        // changed providers. A full retranslation only preserves human edits.
        const bool continueEdited = creating && str(q,"mode") == "continue" && seed == selected;
        db.query("INSERT OR IGNORE INTO translated_utterances(translation_run_id,utterance_id,translated_text,is_user_edited) "
                 "SELECT ?,t.utterance_id,t.translated_text,t.is_user_edited FROM translated_utterances t "
                 "JOIN translation_runs v ON v.id=t.translation_run_id "
                 "JOIN transcription_runs r ON r.id=v.transcription_run_id "
                 "WHERE v.id=? AND v.transcription_run_id=? AND v.target_lang=? "
                 "AND (t.is_user_edited=1 OR (?=1 AND r.asr_model_id='Edited manually'))",
                 {tr, seed, run, target, continueEdited ? 1 : 0});
    }
    plan.rows = db.query("SELECT u.id,u.raw_text AS text,u.start_ms AS start,u.end_ms AS end,"
                         "t.id IS NOT NULL AS cached,l.lang FROM transcript_utterances u "
                         "LEFT JOIN native_cue_languages l ON l.utterance_id=u.id "
                         "LEFT JOIN translated_utterances t ON t.utterance_id=u.id AND t.translation_run_id=? "
                         "WHERE u.run_id=? ORDER BY u.start_ms,u.seq_index", {tr,run});
    for (auto &row : plan.rows) {
        if (plan.cue) {
            row["cached"] = row["id"] == plan.cue ? 0 : 1;
            plan.required = 1;
            continue;
        }
        if (q.value("foreignOnly",false) && already_in_target(str(row,"text"),target,str(row,"lang"))) {
            if (row["cached"] == 0)
                db.query("INSERT INTO translated_utterances(translation_run_id,utterance_id,translated_text) "
                         "VALUES(?,?,?)", {tr,row["id"],row["text"]});
            row["cached"] = 1;
            continue;
        }
        ++plan.required;
        if (row["cached"] == 1) ++plan.translated;
    }
    if (!plan.cue) {
        resume_translation(db, run);
        db.choose(id, run, tr);
    }
    return plan;
}

// Store one undo point per line. A NULL previous value means no translation.
bool write_line(Database &db, const string &run, const string &tr, int64_t cue, const string &text) {
    validate_cue(db, run, cue);
    auto old = db.query("SELECT translated_text,is_user_edited FROM translated_utterances "
                        "WHERE translation_run_id=? AND utterance_id=?", {tr, cue});
    if (old.empty() ? text.empty() : old[0]["translated_text"] == text) return false;
    db.query("INSERT OR REPLACE INTO native_translation_undo(version,cue,previous,edited) VALUES(?,?,?,?)",
             {tr, cue, old.empty() ? J(nullptr) : old[0]["translated_text"],
              old.empty() ? J(0) : old[0]["is_user_edited"]});
    if (text.empty()) {
        db.query("DELETE FROM translated_utterances WHERE translation_run_id=? AND utterance_id=?", {tr, cue});
        pause(db, run, false);
    } else {
        db.query("INSERT INTO translated_utterances(translation_run_id,utterance_id,translated_text,is_user_edited) "
                 "VALUES(?,?,?,1) ON CONFLICT(translation_run_id,utterance_id) DO UPDATE SET "
                 "translated_text=excluded.translated_text,is_user_edited=1", {tr,cue,text});
        db.query("UPDATE translation_runs SET prompt_version=substr(prompt_version,length('pending-line:')+1),"
                 "status='partial' WHERE id=? AND status='pending' AND prompt_version LIKE 'pending-line:%'", {tr});
        after_correction(db, run, tr);
    }
    return true;
}

J edit_translation(Database &db, const J &q) {
    const auto op = str(q,"op"), id = str(q,"id"), run = str(q,"run"), tr = str(q,"translation");
    db.exec("BEGIN IMMEDIATE");
    validate_run(db, id, run);
    require(!db.query("SELECT 1 FROM translation_runs WHERE id=? AND transcription_run_id=?", {tr,run}).empty(),
            "Select a subtitle version", "invalid_version");
    supersede_translation(db, id);
    if (op == "clearTranslation") {
        db.query("DELETE FROM translation_runs WHERE id=?", {tr});
        pause(db, run, true);
        db.choose(id,run,"");
        db.query("UPDATE native_progress SET translated='' WHERE media_id=?", {id});
    } else {
        const auto cue = q.at("cue").get<int64_t>();
        validate_cue(db, run, cue);
        if (op == "clearCueTranslation") {
            write_line(db, run, tr, cue, "");
        } else {
            auto undo = db.query("SELECT previous,edited FROM native_translation_undo WHERE version=? AND cue=?",
                                 {tr, cue});
            require(!undo.empty(), "Select a subtitle version", "invalid_cue");
            db.query("DELETE FROM translated_utterances WHERE translation_run_id=? AND utterance_id=?", {tr, cue});
            if (undo[0]["previous"].is_null()) pause(db, run, false);
            else {
                db.query("INSERT INTO translated_utterances(translation_run_id,utterance_id,translated_text,is_user_edited)"
                         " VALUES(?,?,?,?)", {tr, cue, undo[0]["previous"], undo[0]["edited"]});
                after_correction(db, run, tr);
            }
            db.query("DELETE FROM native_translation_undo WHERE version=? AND cue=?", {tr, cue});
        }
        update_translation_status(db, tr);
        db.choose(id,run,tr);
    }
    db.exec("COMMIT");
    return db.timeline(id, "", "", q.value("target","zh-CN"));
}
} // namespace kt
