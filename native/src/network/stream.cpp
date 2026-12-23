#include "hls_cipher.hpp"
#include "stream.hpp"
#include "job.hpp"
#include "kotolia_core.h"
#include <condition_variable>
#include <cstring>
#include <deque>
#include <memory>
#include <mutex>

namespace {
struct Feed {
    std::mutex mutex;
    std::condition_variable available;
    std::string name;
    std::deque<std::vector<uint8_t>> data;
    size_t offset = 0, size = 0;
    std::unique_ptr<kt::HlsCipher> cipher;
    void enqueue(std::vector<uint8_t> bytes) {
        if (bytes.empty()) return;
        size += bytes.size();
        data.push_back(std::move(bytes));
        available.notify_all();
    }
    bool eof = false;
    int64_t requested = -1;
    int expected = 0;
} feed;
} // namespace

// 1 accepted, 0 apply backpressure, -1 stale/invalid session. An empty chunk ends input.
int kt_stream_push(const char *session, const uint8_t *bytes, int count) {
    try {
        std::lock_guard lock(feed.mutex);
        if (!session || !*session || feed.name != session || feed.eof || count < 0 || count > 1024 * 1024 ||
            (count && !bytes) || (!count && feed.cipher))
            return -1;
        if (count == 0)
            feed.eof = true;
        else {
            if (feed.requested >= 0) {
                if (count != feed.expected)
                    return -1;
                feed.requested = -1;
            }
            // Reserve a partial block and padding before mutating the cipher on a retry.
            if (feed.size + count + (feed.cipher ? 32 : 0) > 4 * 1024 * 1024)
                return 0;
            if (feed.cipher) feed.enqueue(feed.cipher->push(bytes, count));
            else feed.enqueue(std::vector<uint8_t>(bytes, bytes + count));
            return 1;
        }
        feed.available.notify_all();
        return 1;
    } catch (...) {
        return -1;
    }
}
namespace kt {
J stream_cipher(const J &q) {
    std::lock_guard lock(feed.mutex);
    require(!feed.name.empty() && feed.name == str(q, "session") && !feed.eof && feed.requested < 0,
            "Audio session unavailable");
    if (q.value("finish", false)) {
        require(bool(feed.cipher), "Invalid segment encryption settings");
        feed.enqueue(feed.cipher->finish());
        feed.cipher.reset();
    } else {
        const auto &values = q.at("key");
        require(!feed.cipher && values.is_array() && values.size() == 16, "Invalid segment key");
        string key;
        for (const auto &v : values) {
            require(v.is_number_integer() && v >= 0 && v <= 255, "Invalid segment key");
            key.push_back(char(v.get<int>()));
        }
        feed.cipher = std::make_unique<HlsCipher>(key, str(q, "iv"));
    }
    return J::object();
}
string stream_name() {
    std::lock_guard lock(feed.mutex);
    return feed.name;
}
void interrupt_stream(const string &session, Job &job) {
    std::lock_guard lock(feed.mutex);
    if (!session.empty() && feed.name == session) {
        job.requestCancel();
        feed.available.notify_all();
    }
}
InputStream::InputStream(const string &session) {
    std::lock_guard lock(feed.mutex);
    require(!session.empty() && feed.name.empty(), "Audio session unavailable");
    feed.name = session;
    feed.eof = false;
}
InputStream::~InputStream() {
    std::lock_guard lock(feed.mutex);
    feed.name.clear();
    feed.data.clear();
    feed.cipher.reset();
    feed.size = feed.offset = 0;
    feed.requested = -1;
    feed.available.notify_all();
}
J stream_range(const string &session) {
    std::unique_lock lock(feed.mutex);
    feed.available.wait_for(lock, std::chrono::milliseconds(250),
                            [&] { return feed.name != session || feed.requested >= 0; });
    if (feed.name != session)
        return {{"done", true}};
    return {{"start", feed.requested}, {"count", feed.expected}};
}

// FFmpeg asks for small absolute reads. Fetch a bounded block on a miss,
// including reads of the MP4 index at the end of the file.
int InputStream::readAt(uint8_t *out, size_t count, Job &job, int64_t offset, int64_t length) {
    require(offset >= 0 && offset <= length, "Invalid online audio position");
    if (offset == length)
        return 0;
    if (rangeStart < 0 || offset < rangeStart || offset - rangeStart >= int64_t(range.size())) {
        std::unique_lock lock(feed.mutex);
        feed.requested = offset;
        feed.expected = int(std::min<int64_t>(1024 * 1024, length - offset));
        feed.available.notify_all();
        while (!feed.eof && !feed.size) {
            job.check();
            feed.available.wait_for(lock, std::chrono::milliseconds(100));
        }
        require(feed.size && int(feed.size) == feed.expected, "Incomplete audio range");
        range = std::move(feed.data.front());
        feed.data.pop_front();
        feed.size = 0;
        rangeStart = offset;
    }
    const auto index = size_t(offset - rangeStart);
    const auto n = std::min(count, range.size() - index);
    std::memcpy(out, range.data() + index, n);
    return int(n);
}
int InputStream::read(uint8_t *out, size_t count, Job &job) {
    std::unique_lock lock(feed.mutex);
    while (!feed.eof && !feed.size) {
        job.check();
        feed.available.wait_for(lock, std::chrono::milliseconds(100));
    }
    if (!feed.size)
        return 0;
    auto &chunk = feed.data.front();
    auto n = std::min(count, chunk.size() - feed.offset);
    std::memcpy(out, chunk.data() + feed.offset, n);
    feed.size -= n;
    feed.offset += n;
    if (feed.offset == chunk.size()) {
        feed.data.pop_front();
        feed.offset = 0;
    }
    return int(n);
}
} // namespace kt
