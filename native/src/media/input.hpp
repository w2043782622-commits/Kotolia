#pragma once
#include "core.hpp"

namespace kt {
struct MediaInput {
    int fd;
    int64_t offset, length;
    void read(void *data, int64_t position, size_t count) const;
    string fingerprint() const;
};
} // namespace kt
