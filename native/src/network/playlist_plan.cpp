#include "hash.hpp"
#include "hls.hpp"
#include <algorithm>

namespace kt {
// Split one on-demand file into fixed windows for range requests.
J plan_ranges(const J &q) {
    int64_t duration = q.at("duration"), length = q.at("length");
    require(length > 0 && duration > 0 && duration <= 86400000, "Invalid on-demand video");
    J windows = J::array();
    for (int64_t t = 0; t < duration; t += 30000)
        windows.push_back({{"anchor", t}, {"end", std::min<int64_t>(duration, t + 30000)}});
    auto key = hash_text(q.dump());
    return {{"windows", windows}, {"fingerprint", key}, {"length", length}};
}

J plan_playlist(const J &q) {
    bool online = q.value("online", false);
    auto plan = playlist(q.at("content"), online || q.value("inspectLive", false));
    if (!online || !plan.contains("parts"))
        return plan;
    auto &parts = plan["parts"];
    const auto after = q.value("after", -1LL);
    // A live reader still needs the unseen tail on its first ENDLIST refresh.
    // Only a new playback should switch to a seekable on-demand plan.
    if (after < 0 && q.value("windows", false) && !plan.value("live", true)) {
        // Keep each VOD request bounded so the next one can follow a seek.
        J windows = J::array(), init = J::array(), group = J::array();
        int64_t begin = 0, end = 0;
        for (size_t i = 0; i < parts.size(); ++i) {
            const auto &part = parts[i];
            if (!part.contains("sequence")) {
                init.push_back(part);
                continue;
            }
            if (group.empty())
                group = init;
            group.push_back(part);
            end += part.at("duration").get<int64_t>();
            if (end - begin >= 15000 || i + 1 == parts.size() || parts[i + 1].value("boundary", false)) {
                windows.push_back({{"anchor", begin}, {"end", end}, {"parts", group}});
                group = J::array();
                begin = end;
            }
        }
        require(!windows.empty() && end > 0, "No readable audio segments");
        plan["fingerprint"] = hash_text(parts.dump());
        plan.erase("parts");
        plan["windows"] = std::move(windows);
        return plan;
    }
    int64_t position = q.value("position", 0LL), anchor = 0;
    auto filtered = J::array();
    if (plan["live"] == true) {
        // Live players can report zero until the first time update. The
        // recognizer rejects negative anchors even when the source is live.
        anchor = std::max<int64_t>(0, position);
        for (size_t i = parts.size(); i > 0 && i + 2 > parts.size(); --i)
            anchor = std::max<int64_t>(0, anchor - parts[i - 1].value("duration", 0LL));
    }
    for (size_t i = 0; i < parts.size(); i++) {
        auto &part = parts[i];
        if (!part.contains("sequence")) {
            if (after < 0)
                filtered.push_back(part);
            continue;
        }
        require(plan["live"] != true || str(part, "key").empty(),
                "Subtitles are unavailable for encrypted live streams.", "encrypted_live_subtitles");
        auto seq = part["sequence"].get<int64_t>();
        if (after >= 0) {
            if (seq <= after)
                continue;
            require(!filtered.empty() || seq == after + 1, "The live stream skipped a segment. Restart subtitles.");
        } else if (plan["live"] == true) {
            if (i + 2 < parts.size())
                continue;
        } else if (anchor + part.value("duration", 0LL) <= position && i + 1 < parts.size()) {
            anchor += part.value("duration", 0LL);
            continue;
        }
        filtered.push_back(part);
    }
    plan["anchor"] = anchor;
    parts = std::move(filtered);
    return plan;
}
} // namespace kt
