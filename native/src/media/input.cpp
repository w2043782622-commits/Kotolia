#include "core.hpp"
#include "hash.hpp"
#include "input.hpp"
#include <unistd.h>
#include <cerrno>

namespace kt {
void MediaInput::read(void *data, int64_t position, size_t count) const {
    require(fd >= 0 && offset >= 0 && length > 0 && offset <= INT64_MAX - length &&
            position >= 0 && position <= length && count <= uint64_t(length - position),
            "Invalid video range");
    auto buffer = static_cast<uint8_t *>(data);
    while (count) {
        auto n = pread(fd, buffer, count, offset + position);
        if (n < 0 && errno == EINTR) continue;
        require(n > 0, "This video can’t be read at arbitrary positions.", "media_read_failed");
        buffer += n;
        position += n;
        count -= n;
    }
}

string MediaInput::fingerprint() const {
    require(length > 0, "Unable to read the video size");
    // Bound import I/O even for multi-gigabyte videos. Sample the selected slice only.
    const auto size = std::min<int64_t>(length, 32768);
    string sample(size * 3, '\0');
    for (int i = 0; i < 3; ++i)
        read(sample.data() + i * size, i == 1 ? (length - size) / 2 : i == 2 ? length - size : 0, size);
    return hash_text(std::to_string(length) + ":" + sample);
}
} // namespace kt
