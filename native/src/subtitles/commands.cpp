#include "bridge/command.hpp"
#include "media/links.hpp"
#include "caption_task.hpp"
#include "bridge/work.hpp"
#include "versions.hpp"
#include "text_tracks.hpp"
#include "kotolia/subtitles.hpp"
#include <regex>
#include <sstream>

namespace kt {
using namespace kotolia;
static J parse_srt(const string &s) {
    require(s.size() < 16 * 1024 * 1024, "Subtitle file is too large");
    std::istringstream input(s);
    std::regex pattern(
        R"(^(\d{1,4}):([0-5]\d):([0-5]\d)[,.](\d{3})\s*-->\s*(\d{1,4}):([0-5]\d):([0-5]\d)[,.](\d{3}).*$)");
    string line;
    J rows = J::array();
    while (std::getline(input, line)) {
        std::smatch m;
        if (!std::regex_match(line, m, pattern))
            continue;
        auto time = [&](int i) -> int64_t {
            return ((std::stoll(m[i]) * 60 + std::stoll(m[i + 1])) * 60 + std::stoll(m[i + 2])) * 1000 +
                   std::stoll(m[i + 3]);
        };
        auto start = time(1), end = time(5);
        string text;
        while (std::getline(input, line)) {
            if (!line.empty() && line.back() == '\r')
                line.pop_back();
            if (line.empty())
                break;
            text += (text.empty() ? "" : "\n") + line;
        }
        if (!text.empty() && end > start)
            rows.push_back({{"start", start}, {"end", end}, {"text", text}});
    }
    require(!rows.empty(), "No valid SRT subtitles found", "invalid_srt");
    return rows;
}

J Command::subtitles() {
    auto media = sql("SELECT * FROM media_assets WHERE id=?", {id});
    require(!media.empty(), "Video not found", "media_missing");
    if (op == "asr" || op == "watch" || op == "embeddedTracks" || op == "checkReference") {
        const auto linked = str(media[0], "local_path").rfind("linked/", 0) == 0;
        require(linked == (source.fd >= 0), "Select the original video again.", "reference_required");
        if (linked)
            require(source.fingerprint() == str(media[0], "sampled_fingerprint"), "The video changed. Import it again.", "source_changed");
        if (op == "checkReference") return J::object();
    }
    auto run = str(q, "run"), tr = str(q, "translation");
    string target = q.value("target", "zh-CN");
    if (op == "embeddedTracks") {
        auto file = str(media[0],"local_path");
        require(valid_path(file), "Invalid local file");
        auto result = embedded_text(root + "/" + file, source, q);
        if (result.contains("tracks")) return caption_plan({{"tracks",result["tracks"]},{"target",target}});
        if (!result.contains("rows")) return result.is_object() ? result : J::object();
        if (result["rows"].empty()) return J::object();
        save_source(db,q,std::move(result["rows"]));
        return {{"saved",true}};
    }
    if (op == "reuseText") {
        auto rows = external_text(q);
        if (rows.empty()) return J::object();
        save_source(db,q,std::move(rows));
        return {{"saved",true}};
    }
    if (op == "studio") {
        if (!run.empty()) {
            db.exec("BEGIN IMMEDIATE");
            supersede_translation(db,id);
        }
        if (!run.empty() && !tr.empty()) {
            require(!sql("SELECT 1 FROM translation_runs t JOIN transcription_runs r "
                         "ON r.id=t.transcription_run_id WHERE r.id=? AND r.media_id=? AND t.id=?",
                         {run,id,tr}).empty(), "Select a subtitle version", "invalid_version");
            resume_translation(db, run);
        }
        auto view = db.timeline(id, run, tr, target);
        if (!run.empty()) {
            db.choose(id, view["run"], view["translation"]);
            db.exec("COMMIT");
        }
        return view;
    }
    if (op == "export") {
        auto view = db.timeline(id, run, tr, target);
        std::vector<Cue> cues;
        int64_t offset = view["offset"];
        for (auto &r : view["rows"])
            cues.push_back({r["start"].get<int64_t>() + offset, r["end"].get<int64_t>() + offset,
                            int64_t(cues.size()), r["text"], r["translation"], r["color"]});
        auto mode = str(q, "mode");
        return {{"content", export_subtitles(cues, str(q, "format") == "ass" ? Format::ass : Format::srt,
                                             mode == "original"      ? Track::original
                                             : mode == "translation" ? Track::translation
                                                                     : Track::bilingual)}};
    }
    Work work;
    if (op == "clearTranslation" || op == "clearCueTranslation" || op == "undoCueTranslation")
        return edit_translation(db, q);
    if (op == "save" || op == "import") {
        save_source(db, q, op == "save" ? q.at("rows") : parse_srt(q.at("content")));
    } else if (op == "deleteTranslation" || op == "deleteRun") {
        db.exec("BEGIN IMMEDIATE");
        supersede_translation(db,id);
        if (op == "deleteTranslation")
            sql("DELETE FROM translation_runs WHERE id=? AND transcription_run_id IN (SELECT id FROM "
                "transcription_runs WHERE media_id=?)", {tr, id});
        else
            sql("DELETE FROM transcription_runs WHERE id=? AND media_id=?", {run, id});
        auto view = db.timeline(id, "", "", target);
        db.exec("COMMIT");
        return view;
    } else if (op == "offset") {
        sql("UPDATE transcription_runs SET time_offset_ms=? WHERE id=? AND media_id=?",
            {q.at("offset"), run, id});
    } else {
        CaptionTask task{db, root, q, source, media, id, run, tr, target, work, work.job()};
        if (op == "listen" || op == "watch") return task.playback();
        if (op == "asr") return task.recognize();
        if (op == "translate") return task.translate_text();
        throw Failure("unknown_action", "Unknown action");
    }
    return db.timeline(id, "", "", target);
}
} // namespace kt
