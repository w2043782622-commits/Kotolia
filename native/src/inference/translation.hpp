#pragma once
#include "job.hpp"

namespace kt {
void translate(const string &root, const J &rows, const J &request, Job &job, Publish publish);
void set_translation_idle(int minutes);
void release_translation();
using Translator = std::function<string(const string &)>;
void with_translator(const string &root, const J &request, Job &job, std::function<void(Translator)> use);
} // namespace kt
