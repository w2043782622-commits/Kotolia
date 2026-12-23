#include "models/catalog.hpp"
#include "models/install.hpp"
#include "caption_task.hpp"
#include "inference/recognition.hpp"
#include "versions.hpp"
#include <algorithm>

namespace kt {
namespace {
// Re-decoding an already split interval can return both speakers in either
// order. Keep the untouched sibling and select only the requested track.
void keep_selected_track(J &lines, const J &selected, const J &other) {
    if (lines.size() != 2 || !lines[0].value("overlap", 0) ||
        lines[0]["start"] != lines[1]["start"] || lines[0]["end"] != lines[1]["end"]) return;
    int discard = -1;
    for (int i = 0; i < 2; ++i) {
        if (lines[i]["text"] == other["text"] || lines[1-i]["text"] == selected["text"]) {
            discard = i;
            break;
        }
        if (!str(other, "lang").empty() && lines[i]["lang"] == other["lang"] &&
            lines[1-i]["lang"] != other["lang"]) discard = i;
    }
    // A same-language pair may be indistinguishable after a manual edit.
    if (discard < 0) discard = other.at("id").get<int64_t>() < selected.at("id").get<int64_t>() ? 0 : 1;
    lines.erase(lines.begin() + discard);
}
} // namespace

J CaptionTask::regenerate(const string &file) {
    const auto &request = q.at("regenerate");
    auto view = db.timeline(id, "", "", target);
    require(view.at("run") == request.at("run") && view.at("translation") == request.at("translation") &&
            view.at("selectionGeneration") == request.at("selectionGeneration"),
            "Select a subtitle version", "invalid_version");
    auto &rows = view.at("rows");
    const auto selected = std::find_if(rows.begin(), rows.end(), [&](const J &r) {
        return r.at("id") == request.at("cue");
    });
    require(selected != rows.end(), "Select a subtitle version", "invalid_cue");
    const int64_t offset = view.at("offset");
    const int64_t start = std::max<int64_t>(0, selected->at("start").get<int64_t>() + offset);
    const int64_t end = selected->at("end").get<int64_t>() + offset;
    require(start < end && end <= INT64_MAX / 1000 - 1600, "Invalid time range");
    auto options = q;
    const bool ranged = !file.empty() || q.value("rangeLength", 0LL) > 0;
    if (ranged) options["anchor"] = start;
    else require(q.value("anchor", -1LL) >= 0 && q.value("anchor", -1LL) <= start &&
                 q.value("windowEnd", 0LL) >= end, "Invalid time range");
    options["windowEnd"] = end;
    options["clipFrom"] = start;
    const bool split = q.value("overlapOnly", false);
    if (split) require(ready(root, model(catalog()["defaults"].at("separationId"))),
                       "Download the voice separation model first.");
    J result = J::array();
    const auto sibling = std::find_if(rows.begin(), rows.end(), [&](const J &other) {
        return other.at("id") != selected->at("id") && other.at("start") == selected->at("start") &&
               other.at("end") == selected->at("end") && other.value("overlap", 0);
    });
    SpeakerSession session;
    session.knownOverlap = split && sibling != rows.end() && selected->value("overlap", 0) && end - start <= 8000;
    session.commit = [&](const SpeakerBatch &batch) {
        for (const auto &r : batch.rows) result.push_back(r);
    };
    transcribe(root, file, options, job, [&](const J &r) { result.push_back(r); },
               source, split ? &session : nullptr);
    job.check();
    require(!result.empty(), "No speech detected", "no_speech");
    if (sibling != rows.end()) keep_selected_track(result, *selected, *sibling);
    const bool oneInterval = result.size() == 1 ||
        (result.size() == 2 && result[0]["start"] == result[1]["start"] && result[0]["end"] == result[1]["end"]);
    for (auto &r : result) {
        r["start"] = oneInterval ? selected->at("start").get<int64_t>()
                                 : std::max(selected->at("start").get<int64_t>(), r.at("start").get<int64_t>() - offset);
        r["end"] = oneInterval ? selected->at("end").get<int64_t>()
                               : std::min(selected->at("end").get<int64_t>(), r.at("end").get<int64_t>() - offset);
        r["originalOrder"] = int(selected - rows.begin());
    }
    const auto insertion = rows.erase(selected);
    rows.insert(insertion, result.begin(), result.end());
    J save = {{"op", "save"}, {"id", id}, {"run", view.at("run")}, {"translation", view.at("translation")},
              {"target", target}, {"offset", offset}, {"selectionGeneration", view.at("selectionGeneration")}};
    J changed = J::array();
    job.check();
    save_source(db, save, std::move(rows), &changed);
    auto revised = db.timeline(id, "", "", target);
    const string revisedRun = str(revised, "run");
    // Use the same single-line translation path as the editor. Never fill
    // unrelated gaps or send the entire source to a translation service.
    if (!str(q, "llm").empty()) {
        for (const auto &entry : changed) {
            job.check();
            auto translate = q;
            translate["op"] = "translate";
            translate["model"] = q.at("llm");
            translate["mode"] = "line";
            translate["cue"] = entry.at("id");
            translate["run"] = revisedRun;
            translate["translation"] = revised.at("translation");
            CaptionTask task{db, root, translate, source, media, id, revisedRun, str(revised, "translation"),
                             target, work, job};
            revised = task.translate_text();
        }
    }
    return {{"regenerated", changed}, {"run", revisedRun}};
}
} // namespace kt
