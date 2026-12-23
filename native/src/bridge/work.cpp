#include "work.hpp"
#include "network/stream.hpp"
#include "job.hpp"
#include <atomic>
#include <mutex>

namespace kt {
static std::mutex busy;
static Job active;
static std::mutex cursorLock;
static string cursorSession;
static int64_t cursorRevision = 0;
static std::atomic<bool> running{false};

Work::Work() : lock(busy, std::try_to_lock) {
    require(lock.owns_lock(), "Wait for the current task to finish.", "worker_busy");
    active.cancel = false;
    active.percent = 0;
    active.phase = "";
    active.processedMs = active.totalMs = 0;
    active.readyWindowEnd = 0;
    active.translated = active.required = 0;
    active.firstTranslation = false;
    active.separationFailed = false;
    active.cpuFallback = false;
    running = true;
}

Work::~Work() {
    std::lock_guard guard(cursorLock);
    cursorSession.clear();
    running = false;
}

Job &Work::job() const { return active; }

void Work::follow(const J &q, bool translating) {
    std::lock_guard guard(cursorLock);
    cursorSession = str(q, "session");
    if (translating) {
        cursorRevision = 0;
        active.playhead = std::max<int64_t>(0, q.value("position", int64_t(0)));
    }
}

J Work::control(const string &op, const J &q) {
    if (op == "interruptWindow") {
        std::lock_guard guard(cursorLock);
        auto token = str(q, "session");
        if (!token.empty() && token == cursorSession)
            active.requestCancel();
        else
            interrupt_stream(token, active);
        return J::object();
    }
    if (op == "cancel") {
        active.requestCancel();
        return J::object();
    }
    if (op == "translationPosition") {
        std::lock_guard guard(cursorLock);
        auto revision = q.value("revision", int64_t(0));
        if (!cursorSession.empty() && cursorSession == str(q, "session") && revision > cursorRevision) {
            cursorRevision = revision;
            active.playhead = std::max<int64_t>(0, q.value("position", int64_t(0)));
            return {{"accepted", true}};
        }
        return {{"accepted", false}};
    }
    if (op == "status")
        return {{"stream", stream_name()}, {"running", running.load()}, {"percent", active.percent.load()},
                {"phase", active.phase.load()}, {"processedMs", active.processedMs.load()},
                {"readyWindowEnd", active.readyWindowEnd.load()},
                {"totalMs", active.totalMs.load()}, {"translated", active.translated.load()},
                {"required", active.required.load()},
                {"firstTranslation", active.firstTranslation.load()}};
    throw Failure("unknown_action", "Unknown action");
}
} // namespace kt
