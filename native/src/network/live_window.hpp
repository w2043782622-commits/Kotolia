#pragma once
#include "hash.hpp"
#include "hls.hpp"

#include "core.hpp"
#include <algorithm>
#include <atomic>
#include <unistd.h>
#include <chrono>
#include <condition_variable>
#include <fstream>
#include <iomanip>
#include <map>
#include <mutex>
#include <sstream>

namespace kt {
// Accessed under the parent preview's lock. Only the platform producer sees
// remote URLs. Both consumers address the same (rendition, sequence) object.
class LiveWindow {
    using Clock = std::chrono::steady_clock;
    struct Resource {
        string url, type, data, entry, init;
        int64_t first = 0;
        int track = 0, priority = 0, readers = 0;
        bool manifest = false;
        Clock::time_point touched = Clock::now();
    };
    std::map<string, Resource> files;
    Clock::time_point refresh[2];
    int target[2] = {};
    string active;
    int job = 0;
    size_t bytes = 0;

    void update(int track, const J &plan) {
        auto &parts = plan.at("parts");
        bool fragmented = plan.at("fragmented");
        string prefix = track ? "a" : "v";
        auto first = fragmented ? 1u : 0u;
        require(parts.size() > first && parts.size() <= 512, "Invalid live playlist");
        auto start = parts.at(first).at("sequence").get<int64_t>();
        std::ostringstream body;
        require(start >= 0, "Invalid live sequence");
        int longest = std::clamp(plan.value("targetDuration", 1), 1, 86400);
        string initTag;
        for (const auto &p : parts) {
            require(str(p, "key").empty(), "Encrypted live stream");
            bool init = !p.contains("sequence");
            auto ext = init ? ".mp4" : fragmented ? ".m4s" : ".ts";
            auto path = prefix + (init ? hash_text(str(p,"url")) : std::to_string(p.at("sequence").get<int64_t>())) + ext;
            require(str(p, "url").size() <= 8192 && files.size() < 4096, "Invalid live resource");
            auto &file = files[path];
            file.track = track;
            file.url = p.at("url").get<string>();
            file.type = fragmented ? "video/mp4" : "video/mp2t";
            file.touched = Clock::now();
            if (init) {
                initTag = "#EXT-X-MAP:URI=\"" + path + "\"\n";
                continue;
            }
            int ms = p.at("duration");
            require(ms > 0 && ms <= 86400000, "Invalid segment duration");
            longest = std::max(longest, (ms + 999) / 1000);
            std::ostringstream entry;
            if (p.value("boundary", false)) entry << "#EXT-X-DISCONTINUITY\n";
            entry << "#EXTINF:" << std::fixed << std::setprecision(3) << ms / 1000.0 << ",\n" << path << "\n";
            file.entry = entry.str();
            file.init = initTag;
            body << file.entry;
        }
        target[track] = std::max(target[track], longest);
        auto &list = files[track ? "audio.m3u8" : "video.m3u8"];
        list.manifest = true;
        list.track = track;
        list.type = "application/vnd.apple.mpegurl";
        list.first = start;
        list.init = initTag;
        list.data = body.str();
        if (!plan.at("live").get<bool>()) {
            list.data += "#EXT-X-ENDLIST\n";
            refresh[track] = Clock::time_point::max();
        } else refresh[track] = Clock::now() + std::chrono::milliseconds(std::clamp(longest * 500, 500, 4000));
    }
    // Keep the player at the origin's live edge. A lagging recognizer may
    // still consume the contiguous cached tail before the current playlist.
    string manifest(const Resource &list, bool captions) const {
        int64_t first = list.first;
        string tail;
        if (captions) {
            string prefix = list.track ? "a" : "v";
            auto suffix = list.init.empty() ? ".ts" : ".m4s";
            while (first > 0 && list.first - first < 64) {
                auto it = files.find(prefix + std::to_string(first - 1) + suffix);
                if (it == files.end() || it->second.data.empty() || it->second.init != list.init) break;
                tail = it->second.entry + tail;
                --first;
            }
        }
        return "#EXTM3U\n#EXT-X-VERSION:7\n#EXT-X-TARGETDURATION:" + std::to_string(target[list.track]) +
               "\n#EXT-X-MEDIA-SEQUENCE:" + std::to_string(first) + "\n" + list.init + tail + list.data;
    }
    void trim() {
        auto cutoff = Clock::now() - std::chrono::seconds(40);
        while (true) {
            auto oldest = files.end();
            for (auto it = files.begin(); it != files.end();) {
                auto &r = it->second;
                if (!r.manifest && !r.readers && it->first != active) {
                    if (r.touched < cutoff) {
                        bytes -= r.data.size();
                        it = files.erase(it);
                        continue;
                    }
                    if (!r.data.empty() && (oldest == files.end() || r.touched < oldest->second.touched))
                        oldest = it;
                }
                ++it;
            }
            if (bytes <= 48 * 1024 * 1024 || oldest == files.end()) break;
            bytes -= oldest->second.data.size();
            string().swap(oldest->second.data);
        }
    }

  public:
    explicit LiveWindow(const J &plans) {
        require(plans.size() == 1 || plans.size() == 2, "Invalid live tracks");
        update(0, plans.at(0));
        if (plans.size() == 2) update(1, plans.at(1));
    }
    bool pending() const {
        for (auto &entry : files)
            if (entry.second.priority) return true;
        return false;
    }
    J next(int done, const string &base, std::condition_variable &changed) {
        require(active.empty() || done >= 0, "Live transfer still active");
        if (done >= 0) {
            require(!active.empty() && done == job, "Unexpected live segment");
            auto &r = files.at(active);
            auto path = base + ".live";
            std::ifstream in(path, std::ios::binary | std::ios::ate);
            auto size = in.tellg();
            require(size > 0 && size <= 32 * 1024 * 1024, "Invalid live resource");
            string data(size_t(size), '\0');
            require(bool(in.seekg(0).read(data.data(), size)), "Incomplete live resource");
            unlink(path.c_str());
            if (r.manifest) update(r.track, playlist(data, true));
            else {
                bytes += data.size();
                r.data = std::move(data);
                r.touched = Clock::now();
            }
            r.priority = 0;
            active.clear();
            trim();
            changed.notify_all();
        }
        int priority = 0;
        for (auto &[path, r] : files)
            if (r.priority > priority) { priority = r.priority; active = path; }
        if (!priority) return {{"idle", true}};
        auto &r = files.at(active);
        return {{"index", ++job}, {"track", r.track}, {"manifest", r.manifest}, {"url", r.url}};
    }
    void read(string path, bool captions, string &body, string &type, std::unique_lock<std::mutex> &guard,
              std::condition_variable &changed, const std::atomic<bool> &stopped) {
        if (path == "index.m3u8") path = "video.m3u8";
        auto &r = files.at(path);
        ++r.readers;
        if (r.data.empty() || (r.manifest && Clock::now() >= refresh[r.track])) {
            r.priority = std::max(r.priority, captions ? 1 : 2);
            changed.notify_all();
            changed.wait_for(guard, std::chrono::seconds(25), [&] { return stopped || !r.priority; });
        }
        --r.readers;
        if (!r.readers && active != path) r.priority = 0;
        require(!stopped && !r.data.empty(), "Live resource unavailable");
        if (r.manifest) body = manifest(r, captions);
        else body = r.data;
        type = r.type;
        trim();
    }
};
} // namespace kt
