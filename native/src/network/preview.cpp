// Loopback-only, one short-lived capability per download. No remote fetching,
// path traversal or arbitrary file serving: only the active plan is addressable.
#include "core.hpp"
#include <arpa/inet.h>
#include <fcntl.h>
#include <poll.h>
#include <strings.h>
#include <cctype>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>
#include <algorithm>
#include <condition_variable>
#include <fstream>
#include <deque>
#include <sys/stat.h>
#include <iomanip>
#include <map>
#include <sstream>
#include <thread>
#include <unordered_map>

#include "live_window.hpp"

namespace kt {
namespace {
constexpr int block = 1024 * 1024;
struct Socket {
    int fd = -1;
    ~Socket() {
        if (fd >= 0)
            close(fd);
    }
    bool sendAll(const void *data, size_t size) {
        auto p = static_cast<const uint8_t *>(data);
        while (size) {
#ifdef MSG_NOSIGNAL
            auto n = send(fd, p, size, MSG_NOSIGNAL);
#else
            auto n = send(fd, p, size, 0);
#endif
            if (n <= 0)
                return false;
            p += n;
            size -= n;
        }
        return true;
    }
};

struct Preview {
    string base, token, route, fileType, identity;
    Socket listener, direct;
    J plan;
    std::unique_ptr<LiveWindow> live;
    std::unordered_map<string, string> lists;
    std::vector<std::thread> workers;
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
    std::vector<int> demand, captionDemand;
    std::vector<string> keys;
    size_t cursor = 0, readyCount = 0;
    std::vector<int> outstanding;
    int64_t length = 0;
    int64_t cached = 0;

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
    ~Preview() {
        stop();
        for (auto &thread : workers)
            if (thread.joinable())
                thread.join();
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
    string start(const string &root, const J &q) {
        auto id = str(q, "id");
        token = str(q, "token");
        for (auto &value : {id, token})
            require(value.size() == 36 && value.find_first_not_of("0123456789abcdefABCDEF-") == string::npos,
                    "Invalid download session");
        base = root + "/incoming/" + id;
        route = "/" + token + "/";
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
        listener.fd = socket(AF_INET, SOCK_STREAM, 0);
        sockaddr_in endpoint{};
        endpoint.sin_family = AF_INET;
        endpoint.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
        socklen_t size = sizeof(endpoint);
        require(listener.fd >= 0 && bind(listener.fd, reinterpret_cast<sockaddr *>(&endpoint), size) == 0 &&
                    getsockname(listener.fd, reinterpret_cast<sockaddr *>(&endpoint), &size) == 0 &&
                    listen(listener.fd, 16) == 0 && fcntl(listener.fd, F_SETFL, O_NONBLOCK) == 0,
                "Unable to start playback cache", "preview_start_failed");
        for (int i = 0; i < 5; ++i)
            workers.emplace_back([this] { serve(); });
        return "http://127.0.0.1:" + std::to_string(ntohs(endpoint.sin_port)) + route + resource;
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
        int index = jobs.empty() ? -1 : jobs.front();
        if (temporary && index < 0 && done < 0) return {{"idle", true}, {"index", -1}};
        J spans = J::array();
        for (auto [start, end] : downloaded)
            spans.push_back({{"start", start}, {"end", end}});
        return {{"index", index}, {"jobs", jobs}, {"playbackCount", playbackCount},
                {"idle", temporary && index < 0}, {"count", ready.size()},
                {"cached", cached}, {"readyCount", readyCount}, {"downloaded", spans}};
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
    void serve() {
        while (!stopped) {
            pollfd p{listener.fd, POLLIN, 0};
            if (poll(&p, 1, 150) <= 0)
                continue;
            Socket client{accept(listener.fd, nullptr, nullptr)};
            if (client.fd < 0)
                continue;
            fcntl(client.fd, F_SETFL, 0);
#ifdef SO_NOSIGPIPE
            int yes = 1;
            setsockopt(client.fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, sizeof(yes));
#endif
            timeval timeout{4, 0};
            setsockopt(client.fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout));
            setsockopt(client.fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, sizeof(timeout));
            try {
                respond(client);
            } catch (...) {
                static constexpr char error[] =
                    "HTTP/1.1 404 Not Found\r\nConnection: close\r\nContent-Length: 0\r\n\r\n";
                client.sendAll(error, sizeof(error) - 1);
            }
        }
    }
    void respond(Socket &client) {
        string request;
        while (request.find("\r\n\r\n") == string::npos) {
            char buf[2048];
            auto n = recv(client.fd, buf, sizeof(buf), 0);
            require(n > 0 && request.size() < 16384, "request");
            request.append(buf, n);
        }
        std::istringstream lines(request);
        string method, path, protocol;
        lines >> method >> path >> protocol;
        lines.ignore(16384, '\n');
        require((method == "GET" || method == "HEAD") && path.rfind(route, 0) == 0, "route");
        path.erase(0, route.size());
        const bool captions = path.rfind("captions/", 0) == 0;
        if (captions) path.erase(0, 9);
        string body, type;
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
        int64_t size = length ? length : int64_t(body.size()), from = 0, to = size - 1;
        string line;
        bool range = false;
        while (std::getline(lines, line)) {
            if (line == "\r")
                break;
            if (strncasecmp(line.c_str(), "Range: bytes=", 13) != 0)
                continue;
            auto dash = line.find('-', 13);
            require(dash != string::npos, "range");
            if (dash == 13) {
                auto suffix = std::stoll(line.substr(14));
                require(suffix > 0, "range");
                from = std::max<int64_t>(0, size - suffix);
            } else {
                from = std::stoll(line.substr(13, dash - 13));
                if (dash + 1 < line.size() && std::isdigit(static_cast<unsigned char>(line[dash + 1])))
                    to = std::min<int64_t>(to, std::stoll(line.substr(dash + 1)));
            }
            range = true;
        }
        if (from < 0 || from > to) {
            string res = "HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */" +
                         std::to_string(size) + "\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
            client.sendAll(res.data(), res.size());
            return;
        }
        string head = range ? "HTTP/1.1 206 Partial Content\r\nContent-Range: bytes " + std::to_string(from) +
                                  "-" + std::to_string(to) + "/" + std::to_string(size) + "\r\n"
                            : "HTTP/1.1 200 OK\r\n";
        head +=
            "Connection: close\r\nCache-Control: no-store\r\nAccept-Ranges: bytes\r\nContent-Type: " + type +
            "\r\nContent-Length: " + std::to_string(to - from + 1) + "\r\n\r\n";
        if (!client.sendAll(head.data(), head.size()) || method == "HEAD")
            return;
        if (!length) {
            client.sendAll(body.data() + from, to - from + 1);
            return;
        }
        std::vector<char> buf(65536);
        while (!stopped && from <= to) {
            const int index = int(from / block);
            size_t n = std::min<int64_t>({int64_t(buf.size()), to - from + 1, block - (from % block)});
            {
                std::unique_lock guard(lock);
                if (!waitFor(index, captions, guard)) return;
                if (temporary) {
                    auto &data = blocks.at(index);
                    std::copy_n(data.data() + from % block, n, buf.data());
                } else if (pread(direct.fd, buf.data(), n, from) != ssize_t(n)) return;
            }
            if (!client.sendAll(buf.data(), n))
                return;
            from += n;
        }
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
                    return entry.second->base == root + "/incoming/" + str(q, "id");
                }), "Finish the previous download and playback first.");
        auto session = std::make_shared<Preview>();
        auto url = session->start(root, q);
        sessions.emplace(token, std::move(session));
        return {{"url", url}};
    }
    if (q["op"] == "previewRange") {
        const auto start = q.value("start", -1LL), count = q.value("count", 0LL);
        if (!active || active->temporary || start < 0 || count <= 0 ||
            count > block || start > active->length - count || q.value("length", 0LL) != active->length)
            return {{"ready", false}};
        // The producer advances under sessionLock. Never read a sparse hole
        // or promote a speculative subtitle read to a player seek.
        for (auto i = start / block; i <= (start + count - 1) / block; ++i)
            if (!active->ready[i]) return {{"ready", false}};
        return {{"ready", true}};
    }
    if (!active) {
        require(q["op"] == "previewClose", "Playback cache closed");
        return J::object();
    }
    if (q["op"] == "previewClose") {
        active->checkpoint();
        auto closing = std::move(found->second);
        sessions.erase(found);
        guard.unlock();
        closing->stop();
        return J::object();
    }
    if (active->temporary && q.value("wait", false) && q.value("done", -1) < 0 && !q.value("save", false)) {
        // Sleep outside the session registry. A player seek wakes the producer
        // immediately, while a timeout lets the platform observe save/cancel.
        auto session = found->second;
        guard.unlock();
        {
            std::unique_lock lock(session->lock);
            session->changed.wait_for(lock, std::chrono::milliseconds(450), [&] {
                return session->stopped || (session->live && session->live->pending()) || !session->demand.empty() || !session->captionDemand.empty();
            });
        }
        guard.lock();
        auto current = sessions.find(token);
        require(current != sessions.end() && current->second == session, "Playback cache closed");
    }
    if (active->live) {
        auto session = found->second;
        guard.unlock();
        std::unique_lock lock(session->lock);
        return session->live->next(q.value("done", -1), session->base, session->changed);
    }
    return active->advance(q.value("done", -1), q.value("save", false), q.value("parallel", false),
                           q.value("connections", 6));
}
} // namespace kt
