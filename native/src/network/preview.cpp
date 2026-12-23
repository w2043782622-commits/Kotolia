#include "preview_server.hpp"
#include "preview.hpp"
#include <memory>
#include <mutex>

namespace kt {
namespace {
// Destroy the server first so all readers exit before their cache is released.
struct Preview {
    PreviewCache cache;
    PreviewServer server{cache};

    string start(const string &root, const J &q) {
        const auto id = str(q, "id"), token = str(q, "token");
        for (auto &value : {id, token})
            require(value.size() == 36 && value.find_first_not_of("0123456789abcdefABCDEF-") == string::npos,
                    "Invalid download session");
        return server.start(token, cache.prepare(root + "/incoming/" + id, q));
    }
};

std::mutex sessionLock;
std::map<string, std::shared_ptr<Preview>> sessions;
} // namespace

J preview(const string &root, const J &q) {
    std::unique_lock guard(sessionLock);
    const auto token = str(q, "token");
    auto found = sessions.find(token);
    auto active = found == sessions.end() ? nullptr : found->second.get();
    if (q["op"] == "previewOpen") {
        // Six downloads plus playback and a retiring player cache.
        require(!active && sessions.size() < 8 &&
                std::none_of(sessions.begin(), sessions.end(), [&](const auto &entry) {
                    return entry.second->cache.path() == root + "/incoming/" + str(q, "id");
                }), "Finish the previous download and playback first.");
        auto session = std::make_shared<Preview>();
        auto url = session->start(root, q);
        sessions.emplace(token, std::move(session));
        return {{"url", url}};
    }
    if (q["op"] == "previewRange")
        return {{"ready", active && active->cache.available(q)}};
    if (!active) {
        require(q["op"] == "previewClose", "Playback cache closed");
        return J::object();
    }
    if (q["op"] == "previewClose") {
        active->cache.checkpoint();
        auto closing = std::move(found->second);
        sessions.erase(found);
        guard.unlock();
        closing->cache.stop();
        return J::object();
    }
    if (active->cache.onDemand() && q.value("wait", false) && q.value("done", -1) < 0 && !q.value("save", false)) {
        // Sleep outside the session registry. A player seek wakes the producer
        // immediately, while a timeout lets the platform observe save/cancel.
        auto session = found->second;
        guard.unlock();
        session->cache.waitForDemand();
        guard.lock();
        auto current = sessions.find(token);
        require(current != sessions.end() && current->second == session, "Playback cache closed");
    }
    if (active->cache.isLive()) {
        auto session = found->second;
        guard.unlock();
        return session->cache.nextLive(q.value("done", -1));
    }
    return active->cache.advance(q.value("done", -1), q.value("save", false), q.value("parallel", false),
                           q.value("connections", 6));
}
} // namespace kt
