#pragma once
#include "media/input.hpp"
#include "core.hpp"

namespace kt {
string track_language(string tag);
J embedded_text(const string &path, MediaInput source, const J &request);
J external_text(const J &request);
J caption_plan(const J &request);
} // namespace kt
