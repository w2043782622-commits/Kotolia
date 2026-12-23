#pragma once
#include "job.hpp"

namespace kt {
string hash_text(const string &text);
string hash_file(const string &path, Job &job);
} // namespace kt
