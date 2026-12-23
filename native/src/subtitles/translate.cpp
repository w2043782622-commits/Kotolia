#include "hash.hpp"
#include "models/catalog.hpp"
#include "inference/translation.hpp"
#include "caption_task.hpp"
#include "versions.hpp"

namespace kt {
string prompt_version(const J &q, string base) {
    const auto lines = q.value("contextLines", 0);
    require(lines >= 0 && lines <= 20, "Choose 0–20 previous lines.");
    if (lines) base += ":ctx" + std::to_string(lines) + ":prefix2";
    const auto backend = q.value("translationBackend", "cpu");
    require(backend == "cpu" || backend == "metal" || backend == "vulkan" || backend == "hexagon" || backend == "opencl",
            "Unsupported translation hardware", "unsupported_backend");
    if (backend != "cpu")
        base += ":" + backend;
    const auto text = str(q, "translationPrompt");
    require(text.size() <= 1024 && text.find('\0') == string::npos, "The prompt is too long or contains invalid characters.", "invalid_prompt");
    return text.empty() ? base + ":faithful2" : base + ":custom1:" + hash_text(text);
}

void CaptionTask::recordFallback() {
    if (job.cpuFallback && !recordedFallback) {
        sql("UPDATE translation_runs SET prompt_version=prompt_version || ':fallback' "
            "WHERE id=? AND prompt_version NOT LIKE '%:fallback'", {tr});
        recordedFallback = true;
    }
}

J CaptionTask::translate_text() {
    work.follow(q, true);
    job.phase = "translate";
    const auto prompt = prompt_version(q, "native1");
    const auto &spec = model(str(q, "model"));
    require(spec["category"] == "translation", "Model not found", "model_unknown");
    db.exec("BEGIN IMMEDIATE");
    auto plan = prepare_version(db, q, spec.at("revision"), prompt);
    tr = plan.version;
    job.required = plan.required;
    job.translated = plan.translated;
    db.exec("COMMIT");

    bool unchanged = false;
    translate(root, plan.rows, q, job, [&](const J &r) {
        const auto text = str(r, "translation");
        require(text.find_first_not_of(" \t\n\r") != string::npos, "Unable to complete action", "empty_translation");
        job.check();
        db.exec("BEGIN IMMEDIATE");
        recordFallback();
        if (plan.cue) {
            unchanged = !write_line(db, run, tr, plan.cue, text);
            db.choose(id, run, tr);
        } else {
            sql("INSERT INTO translated_utterances(translation_run_id,utterance_id,translated_text) VALUES(?,?,?)",
                {tr, r.at("id"), text});
            sql("DELETE FROM native_translation_undo WHERE version=? AND cue=?", {tr, r.at("id")});
        }
        db.exec("COMMIT");
        ++job.translated;
        job.firstTranslation = true;
    });
    update_translation_status(db, tr);
    auto view = db.timeline(id, "", "", target);
    view["unchanged"] = unchanged;
    return view;
}
} // namespace kt
