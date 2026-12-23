#pragma once
#include "job.hpp"

namespace kt {
string model_dir(const string &root, const J &m);
void install(const string &root, const J &m, Job &job);
bool ready(const string &root, const J &m);
} // namespace kt
