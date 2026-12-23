#pragma once
#include "core.hpp"

namespace kt {
const J &prompts();
const J &catalog();
const J &model(const string &id);
const J &vad_model(const J &request);
J model_packs(const J &models);
} // namespace kt
