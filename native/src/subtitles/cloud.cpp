#include "cloud.hpp"
#include "models/catalog.hpp"
#include "playback_translation.hpp"
#include "versions.hpp"
#include <algorithm>
#include <cctype>

namespace kt {
namespace {
// Keep the entire requested window. Consecutive cues share the start of
// their recent context, while the older, sliding tail is labelled separately.
// Never reach across the boundaries enforced by previous_lines().
string grouped_history(string history, size_t index, int limit) {
    if (limit < 6 || history.size() < 120 ||
        std::count(history.begin(), history.end(), '\n') + 1 != limit) return history;
    const size_t width = std::min(6, limit / 2 + 1);
    const size_t older = width - 1 - index % width;
    size_t cut = 0;
    for (size_t i = 0; i < older; ++i) cut = history.find('\n', cut) + 1;
    const auto &labels = prompts().at("contextGroups");
    string grouped = str(labels, "recent") + history.substr(cut);
    if (cut) grouped += "\n" + str(labels, "earlier") + history.substr(0, cut - 1);
    return grouped.size() <= 1800 ? grouped : history;
}

// Session IDs are opaque; neither the credential nor the endpoint belongs in
// the library. An issued cue belongs to an immutable source run and version.
J plan_batch(Database &db, const J &q) {
    const auto run = str(q,"run"), id = str(q,"id");
    const auto revision = str(q,"revision"), model = str(q,"model");
    require(revision.size() == 64 && std::all_of(revision.begin(), revision.end(),
            [](unsigned char c){ return std::isxdigit(c); }) && !model.empty() && model.size() <= 256,
            "Check the service URL and model name.", "cloud_profile");
    const auto context = q.value("contextLines", 0);
    const bool grouped = q.value("deepseek", false) && context >= 6;
    const auto signature = prompt_version(q, grouped ? "cloud1:groups1" : "cloud1");
    db.exec("BEGIN IMMEDIATE");
    auto selection = db.query("SELECT coalesce(g.generation,0) AS generation FROM native_progress p "
                              "LEFT JOIN native_selection_generations g ON g.media_id=p.media_id "
                              "WHERE p.media_id=? AND p.selected=?", {id,run});
    if (q.contains("selectionGeneration"))
        require(!selection.empty() && q["selectionGeneration"] == selection[0]["generation"],
                "Canceled", "stale_translation");
    require(!selection.empty(), "Select a subtitle version", "invalid_version");
    auto plan = prepare_version(db, q, revision, signature);
    auto token = db.uuid();
    db.query("INSERT OR REPLACE INTO native_cloud_sessions(media_id,run_id,version,session,cue,max_cue) "
             "SELECT ?,?,?,?,?,COALESCE(MAX(id),0) FROM transcript_utterances WHERE run_id=?",
             {id,run,plan.version,token,plan.cue,run});
    db.exec("COMMIT");
    J items = J::array();
    for (size_t i = 0; i < plan.rows.size(); ++i) {
        const auto &row = plan.rows[i];
        if (row["cached"] == 1) continue;
        auto history = previous_lines(plan.rows, i, context);
        if (grouped) history = grouped_history(std::move(history), i, context);
        items.push_back({{"cue",row.at("id")},{"start",row.at("start")},{"end",row.at("end")},
                         {"text",row.at("text")},{"previous",std::move(history)}});
    }
    return {{"id",id},{"run",run},{"translation",plan.version},{"session",token},
            {"required",plan.required},{"translated",plan.translated},{"items",std::move(items)}};
}

J accept_result(Database &db, const J &q) {
    auto id = str(q,"id"), run = str(q,"run"), tr = str(q,"translation"), session = str(q,"session");
    db.exec("BEGIN IMMEDIATE");
    auto active = db.query("SELECT c.cue,c.max_cue FROM native_cloud_sessions c JOIN native_progress p "
                           "ON c.media_id=p.media_id AND c.run_id=p.selected WHERE c.media_id=? "
                           "AND c.run_id=? AND c.version=? AND c.session=?", {id,run,tr,session});
    if (active.empty()) {
        db.exec("ROLLBACK");
        return {{"accepted",false}};
    }
    bool changed = true;
    if (str(q,"op") == "cloudFinish") {
        db.query("DELETE FROM native_cloud_sessions WHERE session=?", {session});
        db.query("DELETE FROM translation_runs WHERE id=? AND status='pending' "
                 "AND prompt_version LIKE 'pending-line:%'", {tr});
        update_translation_status(db, tr);
    } else {
        const int64_t cue = q.at("cue");
        const int64_t single = active[0].at("cue");
        auto text = str(q,"text");
        require(text.size() <= 16384 && text.find_first_not_of(" \t\n\r") != string::npos &&
                text.find('\0') == string::npos, "The service did not return a complete translation.", "cloud_reply");
        if (cue <= 0 || cue > active[0].at("max_cue").get<int64_t>() || (single && cue != single)) {
            db.exec("ROLLBACK");
            return {{"accepted",false}};
        }
        if (single) {
            changed = write_line(db, run, tr, cue, text);
            db.query("UPDATE native_cloud_sessions SET max_cue=0 WHERE session=?", {session});
            db.choose(id,run,tr);
            update_translation_status(db, tr);
        } else {
            auto inserted = db.query("INSERT OR IGNORE INTO translated_utterances(translation_run_id,utterance_id,translated_text) "
                                     "SELECT ?,id,? FROM transcript_utterances WHERE run_id=? AND id=? RETURNING id",
                                     {tr,text,run,cue});
            if (inserted.empty()) {
                db.exec("ROLLBACK");
                return {{"accepted",false}};
            }
            db.query("DELETE FROM native_translation_undo WHERE version=? AND cue=?", {tr,cue});
        }
    }
    db.exec("COMMIT");
    return {{"accepted",true},{"unchanged",!changed}};
}
} // namespace

J cloud_translation(Database &db, const J &q) {
    // No Work lease: an ASR window can be decoding while a previous window's
    // text is translated. Every write revalidates the submitting generation.
    return str(q,"op") == "cloudPlan" ? plan_batch(db,q) : accept_result(db,q);
}
} // namespace kt
