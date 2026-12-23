#pragma once
#include "hash.hpp"
#include "hls.hpp"

#include "live_window.hpp"
#include <atomic>
#include <condition_variable>
#include <deque>
#include <fcntl.h>
#include <memory>
#include <mutex>
#include <sys/stat.h>
#include <unordered_map>

namespace kt {
class PreviewCache {
    struct File {
        int fd = -1;
        ~File() { if (fd >= 0) close(fd); }
    } direct;

    string base, fileType, identity;
    J plan;
    std::unique_ptr<LiveWindow> live;
    std::unordered_map<string, string> lists;
    std::mutex lock;
    std::condition_variable changed;
    std::atomic<bool> stopped{false};
    std::vector<bool> ready;
    // A playback-only session fetches on demand. A save request promotes it
    // in place, keeping the capability URL and every resident piece.
    bool temporary = false;
    std::map<int, std::vector<char>> blocks;
    std::deque<std::pair<int, int64_t>> resident;
    int64_t residentBytes = 0;
    std::vector<int64_t> videoEnds;
    std::map<int64_t, int64_t> downloaded;
    std::vector<int> demand, captionDemand;
    std::vector<string> keys;
    size_t cursor = 0, readyCount = 0;
    std::vector<int> outstanding;
    int64_t length = 0;
    int64_t cached = 0;

    void markVideo(int i) {
        if (size_t(i) >= videoEnds.size()) return;
        int64_t start = i ? videoEnds[i - 1] : 0, end = videoEnds[i];
        if (end <= start) return;
        auto next = downloaded.lower_bound(start);
        if (next != downloaded.end() && next->first == end) {
            end = next->second;
            next = downloaded.erase(next);
        }
        if (next != downloaded.begin() && std::prev(next)->second == start)
            std::prev(next)->second = end;
        else downloaded.emplace_hint(next, start, end);
    }
    void retain(int index, int64_t bytes) {
        resident.emplace_back(index, bytes);
        residentBytes += bytes;
        const auto limit = (length ? 24LL : 128LL) * block;
        while (resident.size() > 1 && residentBytes > limit) {
            auto [old, size] = resident.front();
            resident.pop_front();
            residentBytes -= size;
            ready[old] = false;
            --readyCount;
            cursor = std::min(cursor, size_t(old));
            if (length) {
                blocks.erase(old);
                cached -= size;
            } else {
                unlink(segment(old).c_str());
                if (size_t(old) >= videoEnds.size()) continue;
                int64_t start = old ? videoEnds[old - 1] : 0, end = videoEnds[old];
                if (start == end) continue;
                auto range = downloaded.upper_bound(start);
                if (range == downloaded.begin()) continue;
                auto [lo, hi] = *--range;
                downloaded.erase(range);
                if (lo < start) downloaded.emplace(lo, start);
                if (hi > end) downloaded.emplace(end, hi);
            }
        }
    }
    void promote() {
        for (const auto &[index, data] : blocks)
            require(pwrite(direct.fd, data.data(), data.size(), int64_t(index) * block) == ssize_t(data.size()),
                    "Cache write failed");
        blocks.clear();
        resident.clear();
        temporary = false;
    }
    string segment(int i) const {
        return base + (plan.value("nested", false) ? ".parts/" : ".") + std::to_string(i);
    }
    void playlist(const string &name, int from, int to, bool fragmented) {
        int longest = 1;
        std::ostringstream body;
        for (int i = from; i < to; ++i) {
            const auto &part = plan.at("parts")[i];
            if (!part.contains("sequence")) {
                body << "#EXT-X-MAP:URI=\"p" << i << ".mp4\"\n";
                continue;
            }
            if (part.value("boundary", false))
                body << "#EXT-X-DISCONTINUITY\n";
            int ms = part.at("duration");
            require(ms > 0 && ms <= 86400000, "Invalid segment duration");
            longest = std::max(longest, (ms + 999) / 1000);
            body << "#EXTINF:" << std::fixed << std::setprecision(3) << ms / 1000.0 << ",\np" << i
                 << (fragmented ? ".m4s" : ".ts") << "\n";
        }
        lists[name] = "#EXTM3U\n#EXT-X-VERSION:7\n#EXT-X-PLAYLIST-TYPE:VOD\n#EXT-X-TARGETDURATION:" +
                      std::to_string(longest) + "\n" + body.str() + "#EXT-X-ENDLIST\n";
    }
    bool waitFor(int index, bool captions, std::unique_lock<std::mutex> &guard) {
        if (ready[index])
            return true;
        auto &queue = captions ? captionDemand : demand;
        if (std::find(outstanding.begin(), outstanding.end(), index) == outstanding.end() &&
            std::find(queue.begin(), queue.end(), index) == queue.end())
            queue.push_back(index);
        changed.notify_all();
        changed.wait_for(guard, std::chrono::seconds(45), [&] { return stopped || ready[index]; });
        return !stopped && ready[index];
    }

    std::pair<std::vector<int>, size_t> reserve(bool parallel, int connections) {
        while (cursor < ready.size() && ready[cursor])
            ++cursor;
        const size_t slots = parallel && !temporary ? std::clamp(connections, 1, 16) : 1;
        std::vector<int> jobs;
        // Player requests form a prefix. Captions and prefetch use ordinary download slots.
        size_t playbackCount = 0;
        auto available = [&](int index) {
            return !ready[index] && std::find(outstanding.begin(), outstanding.end(), index) == outstanding.end();
        };
        size_t prefetch = cursor;
        while (outstanding.size() < slots) {
            int next = -1;
            while (!demand.empty() || !captionDemand.empty()) {
                const bool playback = !demand.empty();
                auto &queue = playback ? demand : captionDemand;
                int candidate = queue.back();
                queue.pop_back();
                if (available(candidate)) {
                    if (playback) ++playbackCount;
                    next = candidate;
                    break;
                }
            }
            if (next < 0 && !temporary) {
                while (prefetch < ready.size() && !available(int(prefetch))) ++prefetch;
                if (prefetch < ready.size()) next = int(prefetch++);
            }
            if (next < 0) break;
            outstanding.push_back(next);
            jobs.push_back(next);
        }
        return {std::move(jobs), playbackCount};
    }

public:
    static constexpr int block = 1024 * 1024;

    bool closed() const { return stopped; }
    bool isLive() const { return live != nullptr; }
    bool onDemand() const { return temporary; }
    const string &path() const { return base; }
    int64_t size() const { return length; }

    string prepare(const string &file, const J &q) {
        base = file;
        temporary = q.value("onDemand", false);
        length = q.value("length", 0LL);
        string resource = "index.m3u8";
        if (length) {
            require(length > 0 && length <= 128LL * 1024 * block, "Unexpected video size");
            auto ext = str(q, "ext");
            require(ext == "mp4" || ext == "m4v" || ext == "mov" || ext == "mkv" || ext == "webm",
                    "Unsupported format");
            fileType = ext == "webm"  ? "video/webm"
                       : ext == "mkv" ? "video/x-matroska"
                       : ext == "mov" ? "video/quicktime"
                                      : "video/mp4";
            resource = "video." + ext;
            direct.fd = open(base.c_str(), O_RDWR | O_CREAT, 0600);
            require(direct.fd >= 0, "Unable to create download file");
            ready.resize((length + block - 1) / block);
            auto validator = str(q, "validator");
            if (!validator.empty() && !str(q, "source").empty()) {
                identity = hash_text(J::array({str(q, "source"), length, validator}).dump());
                std::ifstream in(base + ".ranges");
                string key, flags;
                auto size = lseek(direct.fd, 0, SEEK_END);
                if (!temporary && in >> key >> flags && key == identity && flags.size() == ready.size() && size <= length) {
                    for (size_t i = 0; i < flags.size(); ++i) {
                        auto end = std::min(length, int64_t(i + 1) * block);
                        if (flags[i] == '1' && end <= size) {
                            ready[i] = true;
                            ++readyCount;
                            cached += end - int64_t(i) * block;
                        }
                    }
                }
            }
            unlink((base + ".ranges").c_str());
            if (!cached)
                require(ftruncate(direct.fd, 0) == 0, "Unable to reset download file");
        } else if (q.contains("livePlans")) {
            require(temporary, "Live video can only be streamed");
            live = std::make_unique<LiveWindow>(q.at("livePlans"));
        } else {
            plan = q.at("plan");
            auto count = int(plan.at("parts").size()), split = plan.value("split", count);
            require(count > 0 && count <= 40000 && split > 0 && split <= count, "Invalid playlist");
            ready.resize(count);
            keys.resize(count);
            int64_t time = 0;
            for (int i = 0; i < split; ++i) {
                const auto &part = plan["parts"][i];
                if (part.contains("sequence")) time += part.at("duration").get<int>();
                videoEnds.push_back(time);
            }
            playlist(split < count ? "video.m3u8" : resource, 0, split, plan.value("fragmented", false));
            if (split < count) {
                playlist("audio.m3u8", split, count, plan.value("audioFragmented", false));
            }
        }
        if ((live && q.at("livePlans").size() == 2) || lists.count("audio.m3u8")) {
            lists[resource] = "#EXTM3U\n#EXT-X-VERSION:7\n"
                              "#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"a\",NAME=\"audio\",DEFAULT=YES,"
                              "AUTOSELECT=YES,URI=\"audio.m3u8\"\n"
                              "#EXT-X-STREAM-INF:BANDWIDTH=8000000,AUDIO=\"a\"\nvideo.m3u8\n";
        }
        return resource;
    }

    // A seek can leave holes. Only reuse blocks acknowledged by advance(), and
    // only if the server still identifies the same representation.
    void checkpoint() {
        if (temporary || identity.empty() || cached == length || !cached)
            return;
        std::ofstream out(base + ".ranges", std::ios::trunc);
        out << identity << '\n';
        for (bool complete : ready)
            out << (complete ? '1' : '0');
    }

    void stop() {
        {
            std::lock_guard guard(lock);
            stopped = true;
        }
        changed.notify_all();
    }

    // Only the producer probes ranges, under the session registry lock.
    bool available(const J &q) const {
        const auto start = q.value("start", -1LL), count = q.value("count", 0LL);
        if (temporary || start < 0 || count <= 0 || count > block ||
            start > length - count || q.value("length", 0LL) != length) return false;
        for (auto i = start / block; i <= (start + count - 1) / block; ++i)
            if (!ready[i]) return false;
        return true;
    }

    void waitForDemand() {
        std::unique_lock guard(lock);
        changed.wait_for(guard, std::chrono::milliseconds(450), [&] {
            return stopped || (live && live->pending()) || !demand.empty() || !captionDemand.empty();
        });
    }

    J nextLive(int done) {
        std::unique_lock guard(lock);
        return live->next(done, base, changed);
    }

    void resolve(const string &path, bool captions, string &body, string &type) {
        auto list = lists.find(path);
        if (list != lists.end()) {
            body = list->second;
            type = "application/vnd.apple.mpegurl";
        } else if (live) {
            std::unique_lock guard(lock);
            live->read(path, captions, body, type, guard, changed, stopped);
        } else if (length) {
            require(path.rfind("video.", 0) == 0, "resource");
            type = fileType;
        } else {
            require(path.size() > 3 && path[0] == 'p', "segment");
            size_t used = 0;
            int i = std::stoi(path.substr(1), &used);
            std::unique_lock guard(lock);
            require(i >= 0 && size_t(i) < ready.size() && path.at(used + 1) == '.' && waitFor(i, captions, guard), "segment");
            auto bytes = hls_bytes(segment(i), static_cast<const J &>(plan).at("parts").at(i), keys[i]);
            body.assign(reinterpret_cast<const char *>(bytes.data()), bytes.size());
            type = path.substr(used + 1) == ".ts" ? "video/mp2t" : "video/mp4";
        }
    }

    bool read(int index, int64_t from, bool captions, char *out, size_t count) {
        std::unique_lock guard(lock);
        if (!waitFor(index, captions, guard)) return false;
        if (!temporary) return pread(direct.fd, out, count, from) == ssize_t(count);
        std::copy_n(blocks.at(index).data() + from % block, count, out);
        return true;
    }

    // Reserve each piece once. Saved ranges and VOD segments have independent
    // staging files. Playback-only sessions remain demand-driven.
    J advance(int done, bool save, bool parallel, int connections) {
        std::lock_guard guard(lock);
        const auto completed = std::find(outstanding.begin(), outstanding.end(), done);
        require(done == -1 ? outstanding.empty() : completed != outstanding.end(), "Unexpected segment order");
        if (temporary && save) promote();
        if (done >= 0) {
            require(size_t(done) < ready.size(), "Invalid download segment");
            if (length) {
                int64_t start = int64_t(done) * block;
                int n = int(std::min<int64_t>(block, length - start));
                std::vector<char> bytes(n);
                const auto path = parallel ? base + ".blocks/" + std::to_string(done) : base + ".block";
                std::ifstream file(path, std::ios::binary);
                require(file.read(bytes.data(), n) && file.peek() == EOF, "Cache write failed");
                if (temporary) {
                    blocks.emplace(done, std::move(bytes));
                    retain(done, n);
                } else require(pwrite(direct.fd, bytes.data(), n, start) == n, "Cache write failed");
                if (parallel) unlink(path.c_str());
                cached += n;
            } else if (!str(plan["parts"][done], "key").empty()) {
                std::ifstream k(segment(done) + ".key", std::ios::binary);
                keys[done].resize(16);
                require(k.read(keys[done].data(), 16) && k.peek() == EOF, "Invalid segment key");
            }
        }
        if (done >= 0) {
            if (temporary && !length) {
                struct stat info{};
                require(stat(segment(done).c_str(), &info) == 0 && info.st_size > 0, "Cache write failed");
                retain(done, info.st_size);
            }
            outstanding.erase(completed);
            ready[done] = true;
            ++readyCount;
            markVideo(done);
            changed.notify_all();
        }
        auto [jobs, playbackCount] = reserve(parallel, connections);
        const int index = jobs.empty() ? -1 : jobs.front();
        if (temporary && index < 0 && done < 0) return {{"idle", true}, {"index", -1}};
        J spans = J::array();
        for (auto [start, end] : downloaded)
            spans.push_back({{"start", start}, {"end", end}});
        return {{"index", index}, {"jobs", jobs}, {"playbackCount", playbackCount},
                {"idle", temporary && index < 0}, {"count", ready.size()},
                {"cached", cached}, {"readyCount", readyCount}, {"downloaded", spans}};
    }
};
} // namespace kt
