#pragma once
#include "job.hpp"
#ifdef KT_LLAMA
#include "core.hpp"
#include "llama.h"

namespace kt {
using Tokens = std::vector<llama_token>;
struct PromptPrefix {
    Tokens tokens;
    size_t instructions = 0;
    string key;
    // Hybrid recurrent states cannot be truncated to an earlier position.
    std::vector<uint8_t> snapshot;
    size_t bytes = 0;
};

struct TranslationState {
    PromptPrefix prefix;
    size_t budget = 0;
    bool snapshotUnavailable = false;
    std::unique_ptr<llama_model, decltype(&llama_model_free)> model{nullptr, llama_model_free};
    std::unique_ptr<llama_context, decltype(&llama_free)> context{nullptr, llama_free};
};

using Lines = std::vector<string>;
struct CueInput {
    string text, previous;
};
struct EncodedLine {
    Tokens tokens;
    size_t fixed;
    string key;
    size_t reusable;
};

EncodedLine encode_line(llama_model *model, const J &q, const CueInput &cue);
Lines decode_lines(TranslationState &state, const std::vector<EncodedLine> &inputs, Job &job);
} // namespace kt
#endif
