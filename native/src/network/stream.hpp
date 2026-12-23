#pragma once
#include "job.hpp"
#include <vector>

namespace kt {
struct InputStream {
    explicit InputStream(const string &session);
    ~InputStream();
    int read(uint8_t *out, size_t count, Job &job);
    int readAt(uint8_t *out, size_t count, Job &job, int64_t offset, int64_t length);
private:
    std::vector<uint8_t> range;
    int64_t rangeStart = -1;
};
string stream_name();
J stream_range(const string &session);
void interrupt_stream(const string &session, Job &job);
J stream_cipher(const J &request);
} // namespace kt
