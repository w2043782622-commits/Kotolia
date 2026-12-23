#pragma once
#include "job.hpp"
#include <vector>

namespace kt {
J playlist(const string &body, bool online);
J plan_playlist(const J &request);
J plan_ranges(const J &request);
std::vector<uint8_t> hls_bytes(const string &file, const J &part, const string &cachedKey = "");
void merge_hls(const string &base, const J &plan, Job &job);
} // namespace kt
