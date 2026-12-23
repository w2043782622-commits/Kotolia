#include "log.hpp"
#include "models/catalog.hpp"
#include <algorithm>
#include <atomic>
#include <cstdio>
#include <ctime>
#include <fstream>
#include <mutex>
#include <string_view>
#include <sys/stat.h>

namespace kt::diagnostics {
namespace {
using namespace std::chrono;
constexpr std::size_t retentionBytes = 5 * 1024 * 1024;
constexpr std::size_t fileLimit = retentionBytes / 2;
std::mutex io;
string current, previous;
std::atomic<unsigned long long> sequence{0};

// Only constants and bounded numeric fields enter the log. Never serialize
// a request, a response, a third-party error message or the media identity.
bool known(std::string_view value, std::initializer_list<std::string_view> choices) {
    return std::find(choices.begin(), choices.end(), value) != choices.end();
}

void write_line(const char *level, const string &message) {
    std::lock_guard lock(io);
    if (current.empty()) return;
    auto now = system_clock::now();
    auto seconds = time_point_cast<std::chrono::seconds>(now);
    auto stamp = system_clock::to_time_t(seconds);
    std::tm utc{};
    if (!gmtime_r(&stamp, &utc)) return;
    char date[32];
    std::strftime(date, sizeof(date), "%Y-%m-%dT%H:%M:%S", &utc);
    char millis[16];
    std::snprintf(millis, sizeof(millis), ".%03dZ ", int(duration_cast<milliseconds>(now - seconds).count()));
    auto line = string(date) + millis + level + " " + message + "\n";
    struct stat info{};
    if (!stat(current.c_str(), &info) && uint64_t(info.st_size) + line.size() > fileLimit) {
        if (std::rename(current.c_str(), previous.c_str())) return;
    }
    std::ofstream(current, std::ios::binary | std::ios::app) << line;
}

string snapshot() {
    std::lock_guard lock(io);
    string text;
    for (const auto &file : {previous, current}) {
        std::ifstream input(file, std::ios::binary | std::ios::ate);
        if (!input) continue;
        const std::streamoff size = input.tellg();
        if (size <= 0) continue;
        const auto count = std::min<std::streamoff>(size, fileLimit);
        const auto offset = text.size();
        text.resize(offset + count);
        input.seekg(0);
        input.read(text.data() + offset, count);
        text.resize(offset + input.gcount());
    }
    require(!text.empty(), "No diagnostic events available");
    return text;
}

} // namespace

J handle(const string &cache, const J &q) {
    if (q.at("op") == "diagnosticExport") return {{"text", snapshot()}};
    if (q.at("op") == "diagnosticStart") {
        const auto platform = str(q, "platform");
        require(known(platform, {"ios", "android", "host"}), "Invalid platform", "invalid_platform");
        {
            std::lock_guard lock(io);
            current = cache + "/kotolia-diagnostics.log";
            previous = current + ".1";
        }
        write_line("INFO", "app.start platform=" + platform +
            " os=" + std::to_string(q.value("os", 0)) + " build=" + std::to_string(q.value("build", 0)));
    } else {
        const auto event = str(q, "event");
        require(known(event, {"app.foreground", "app.background", "app.memory_pressure",
             "player.open_local", "player.open_remote", "player.ready", "player.failed", "player.close",
             "browser.started", "browser.loaded", "browser.failed", "download.started", "download.paused",
             "download.completed", "download.failed", "transfer.failed", "transfer.retry",
             "task.started", "task.completed", "task.cancelled", "task.failed", "import.copy_required",
             "diagnostics.export", "diagnostics.failed"}), "Invalid event", "invalid_event");
        const int code = q.value("code", 0);
        write_line(event.find(".failed") != string::npos ? "ERROR" : "INFO",
                   event + (code ? " code=" + std::to_string(code) : ""));
    }
    return J::object();
}

void Trace::begin(const J &q) noexcept try {
    auto op = str(q, "op");
    if (known(op, {"diagnosticStart", "diagnosticEvent", "diagnosticExport"})) return;
    quiet = known(op, {"status", "position", "translationPosition", "streamRange", "streamCipher", "previewNext", "previewRange", "studio",
                       "cloudRequest", "cloudReply", "cloudWrite"});
    operation = quiet || known(op, {"add", "asr", "bookmark", "bookmarkFolder", "cancel", "checkReference",
        "clearHistory", "played", "saveMedia", "renameMedia", "renameBookmark", "captionPlan", "embeddedTracks", "reuseText", "captionPolicy", "forgetPlayback", "clearPlayback", "historyPolicy", "voiceprintUsage", "clearVoiceprints", "clearTranslation", "clearCueTranslation", "undoCueTranslation",
        "cloudPlan", "cloudProfile", "cloudFinish",
        "delete", "deleteRun", "deleteTranslation", "export", "favorite", "folder", "import",
        "install", "interruptWindow", "linkMedia", "listen", "merge", "migrate", "moveBookmark", "moveBookmarkFolder", "moveMedia",
        "offset", "playlist", "previewClose", "previewOpen", "rangePlan", "resumePlan", "releaseTranslation", "removeBookmark",
        "removeBookmarkFolder", "removeFolder", "removeModel", "save", "saveBookmark", "state", "task",
        "series", "seriesAdd", "seriesOrder", "seriesDetach", "seriesDissolve", "seriesFavorite",
        "translate", "translationIdle", "visit", "watch"}) ? op : "unknown";
    number = ++sequence;
    if (quiet) return;
    string details;
    if (known(op, {"asr", "watch", "listen", "translate", "install", "removeModel"})) {
        // Match against the embedded catalog. Unknown identifiers may contain private input.
        for (const auto field : {"model", "vad", "llm", "id"}) {
            if (string(field) == "id" && op != "install" && op != "removeModel") continue;
            const auto value = str(q, field);
            if (value.empty()) continue;
            for (const auto &entry : catalog().at("models"))
                if (entry.at("id") == value) {
                    details += string(" ") + field + "=" + value;
                    break;
                }
        }
        for (const auto field : {"prefixCacheMiB", "contextLines", "windowCount"})
            if (q.contains(field) && q[field].is_number_integer())
                details += string(" ") + field + "=" + q[field].dump();
    }
    auto backend = str(q, "translationBackend");
    if (known(backend, {"cpu", "metal", "vulkan", "hexagon", "opencl"})) details += " backend=" + backend;
    for (const auto key : {"speakers", "separate", "foreignOnly", "preview", "acceleratorUnavailable"})
        if (q.contains(key) && q[key].is_boolean()) details += string(" ") + key + "=" + q[key].dump();
    const auto status = str(q, "status");
    if (known(status, {"queued","downloading","paused","failed","completed","canceled"})) details += " status=" + status;
    write_line("INFO", "core." + operation + " begin request=" + std::to_string(number) + details);
} catch (...) {}

void Trace::finish(const J &result) const noexcept try {
    if (quiet || operation.empty()) return;
    auto ms = duration_cast<milliseconds>(Clock::now() - start).count();
    string details;
    if (result.contains("cached") && result["cached"].is_boolean()) details += " cached=" + result["cached"].dump();
    if ((operation == "listen" || operation == "watch") && result.contains("translationsWritten") &&
        result["translationsWritten"].is_number_integer())
        details += " translationsWritten=" + result["translationsWritten"].dump();
    for (auto key : {"rows", "windows", "parts"})
        if (result.contains(key) && result[key].is_array())
            details += string(" ") + key + "=" + std::to_string(result[key].size());
    write_line("INFO", "core." + operation + " success request=" + std::to_string(number) +
               " duration_ms=" + std::to_string(ms) + details);
} catch (...) {}

void Trace::fail(const char *code) const noexcept try {
    auto ms = duration_cast<milliseconds>(Clock::now() - start).count();
    write_line(std::string_view(code) == "cancelled" ? "INFO" : "ERROR",
               "core." + (operation.empty() ? "bridge" : operation) + " failed request=" +
               std::to_string(number) + " duration_ms=" + std::to_string(ms) + " reason=" + code);
} catch (...) {}

void cpu_fallback() noexcept try { write_line("WARN", "translation.fallback backend=cpu"); } catch (...) {}
void separation_failed() noexcept try { write_line("WARN", "speech.separation_fallback"); } catch (...) {}
} // namespace kt::diagnostics
