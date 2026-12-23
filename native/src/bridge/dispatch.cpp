#include "diagnostics/log.hpp"
#include "media/input.hpp"
#include "media/links.hpp"
#include "network/hls.hpp"
#include "network/preview.hpp"
#include "network/stream.hpp"
#include "inference/translation.hpp"
#include "subtitles/playback_store.hpp"
#include "bridge/work.hpp"
#include "job.hpp"
#include "bridge/command.hpp"
#include "database/voiceprints.hpp"
#include "subtitles/cloud.hpp"
#include "subtitles/text_tracks.hpp"
#include "kotolia_core.h"
#include "network/hls_cipher.hpp"
#include "media/series.hpp"
#include <cstring>
#include <initializer_list>
#include <string_view>

namespace kt {
Command::Command(const string &root, const J &q, const MediaInput &source, Database &db)
    : root(root), q(q), source(source), db(db), op(q.at("op")), id(str(q, "id")),
      path(str(q, "path")), url(str(q, "url")), title(str(q, "title")), rawUrl(url) {
    if (!url.empty()) {
        url = stableUrl(url);
        if (title == rawUrl)
            title = url;
    }
}

static bool matches(std::string_view op, std::initializer_list<std::string_view> names) {
    for (const auto name : names)
        if (name == op) return true;
    return false;
}

J Command::execute() {
    if (op == "resumePlan") return resume_plan(db, q);
    if (op == "state") return state();
    if (matches(op, {"cloudPlan", "cloudWrite", "cloudFinish"}))
        return cloud_translation(db, q);
    if (op == "voiceprintUsage") return voiceprint_usage(db);
    if (op == "clearVoiceprints") {
        Work work;
        clear_voiceprints(db);
        return J::object();
    }
    if (matches(op, {"migrate", "install", "removeModel"})) return models();
    if (matches(op, {"add", "linkMedia", "delete"})) return media_command();
    if (matches(op, {"series", "seriesAdd", "seriesOrder", "seriesDetach", "seriesDissolve", "seriesFavorite"}))
        return manage_series(db, q);
    if (matches(op, {"played", "saveMedia", "renameMedia", "renameBookmark", "captionPolicy",
                     "forgetPlayback", "clearPlayback", "historyPolicy", "folder", "bookmarkFolder",
                     "moveBookmarkFolder", "removeFolder", "removeBookmarkFolder", "removeBookmark",
                     "moveBookmark", "saveBookmark", "moveMedia", "position", "favorite", "visit",
                     "bookmark", "clearHistory", "task"}))
        return organize();
    if (matches(op, {"embeddedTracks", "checkReference", "reuseText", "studio", "export",
                     "clearTranslation", "clearCueTranslation", "undoCueTranslation", "save",
                     "import", "deleteTranslation", "deleteRun", "offset", "listen", "watch",
                     "asr", "translate"}))
        return subtitles();
    throw Failure("unknown_action", "Unknown action");
}

static J call(const string &root, J &q, const MediaInput &source) {
    const bool privateVoicesReady = q.value("privateVoicesReady", false);
    q.erase("privateVoicesReady");  // Storage policy does not affect inference cache keys.
    const string op = q.at("op");
    if (matches(op, {"cloudProfile", "cloudRequest", "cloudReply"}))
        return cloud_message(q);
    if (matches(op, {"diagnosticStart", "diagnosticEvent", "diagnosticExport"}))
        return diagnostics::handle(root, q);
    if (matches(op, {"cancel", "status", "interruptWindow", "translationPosition"}))
        return Work::control(op, q);
    if (matches(op, {"previewOpen", "previewNext", "previewRange", "previewClose"}))
        return preview(root, q);
    if (op == "streamCipher") return stream_cipher(q);
    if (op == "streamRange")
        return stream_range(str(q, "session"));
    if (op == "rangePlan") return plan_ranges(q);
    if (op == "captionPlan") return caption_plan(q);
    if (op == "playlist") return plan_playlist(q);
    if (op == "merge") {
        const auto id = str(q, "id");
        require(valid_path(id) && id.find("/") == string::npos, "Invalid download ID");
        if (q.value("preview", false)) {
            Job download;
            merge_hls(root + "/incoming/" + id, q.at("plan"), download);
        } else {
            Work work;
            merge_hls(root + "/incoming/" + id, q.at("plan"), work.job());
        }
        return J::object();
    }
    if (op == "translationIdle") {
        set_translation_idle(q.at("minutes").get<int>());
        return J::object();
    }
    if (op == "releaseTranslation") {
        release_translation();
        return J::object();
    }
    Database db(root + "/kotolia.sqlite", privateVoicesReady);
    Command command(root, q, source, db);
    db.init();
    return command.execute();
}
} // namespace kt

static char *failure(const kt::diagnostics::Trace &trace, const char *code, const char *message,
                     const char *field = nullptr) noexcept {
    trace.fail(code);
    try {
        kt::J result = {{"error", message}, {"errorCode", code}};
        if (field) result["errorField"] = field;
        return strdup(result.dump(-1, ' ', false, kt::J::error_handler_t::replace).c_str());
    } catch (...) {
        return strdup("{\"error\":\"Unable to complete action\"}");
    }
}

char *kt_call(const char *root, const char *request) {
    return kt_call_media(root, request, -1, 0, 0);
}
char *kt_call_media(const char *root, const char *request, int fd, int64_t offset, int64_t length) {
    kt::diagnostics::Trace trace;
    try {
        auto q = kt::J::parse(request);
        trace.begin(q);
        auto result = kt::call(root, q, {fd, offset, length});
        trace.finish(result);
        return strdup(result.dump(-1, ' ', false, kt::J::error_handler_t::replace).c_str());
    } catch (const kt::Failure &e) {
        return failure(trace, e.code, e.what(), e.field);
    } catch (const kt::J::exception &e) {
        return failure(trace, "invalid_payload", e.what());
    } catch (const std::invalid_argument &e) {
        return failure(trace, "invalid_argument", e.what());
    } catch (const std::exception &e) {
        return failure(trace, "core_failure", e.what());
    } catch (...) {
        trace.fail("unknown_exception");
    }
    return strdup("{\"error\":\"Unable to complete action\"}");
}
void kt_free(char *result) {
    free(result);
}
