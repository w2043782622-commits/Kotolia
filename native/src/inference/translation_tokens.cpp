#include "translation_tokens.hpp"
#include "hash.hpp"
#include "models/catalog.hpp"
#include "job.hpp"
#ifdef KT_LLAMA
#include "translation_session.hpp"
#include "resources.hpp"
#include <array>
#include <cmath>

namespace kt {
EncodedLine encode_line(llama_model *model, const J &q, const CueInput &cue) {
    const auto id = str(q, "model");
    auto vocab = llama_model_get_vocab(model);
    auto tmpl = llama_model_chat_template(model, nullptr);
    const auto target = q.value("target", "zh-CN");
    const auto &templates = prompts();
    const auto &names = templates.at("languages");
    const auto language = names.at(names.contains(target) ? target : "zh-CN").get<string>();
    const auto style = str(q, "style");
    string prompt = templates.at(style == "literal" || style == "compact" ? style : "natural");
    prompt.replace(prompt.find("{language}"), 10, language);
    const auto extra = str(q, "translationPrompt");
    const string instruction = (extra.empty() ? templates.at("faithful").get<string>() : extra) + "\n\n";
    const bool history = q.value("contextLines", 0) > 0 || !cue.previous.empty();
    const string fixed = history ? instruction : instruction + prompt;
    if (!cue.previous.empty())
        prompt = templates.at("previous").get<string>() + cue.previous + "\n\n" + prompt;
    prompt = instruction + prompt + cue.text;
    llama_chat_message user{"user", prompt.c_str()};
    std::array<char, 16384> buf;
    int n = llama_chat_apply_template(tmpl, &user, 1, true, buf.data(), buf.size());
    string input = n > 0 && n < int(buf.size())
                       ? string(buf.data(), n)
                       : "<|im_start|>user\n" + prompt + "<|im_end|>\n<|im_start|>assistant\n";
    if (id.rfind("qwen", 0) == 0)
        input += "<think>\n\n</think>\n\n";
    std::vector<llama_token> tokens(1800);
    int count = llama_tokenize(vocab, input.data(), input.size(), tokens.data(), tokens.size(), true, true);
    if ((count <= 0 || count > 1800) && !cue.previous.empty()) {
        auto cut = cue.previous.find('\n');
        return encode_line(model, q, {cue.text, cut == string::npos ? "" : cue.previous.substr(cut + 1)});
    }
    if (count <= 0 || count > 1800)
        throw std::invalid_argument(extra.empty() ? "Split this long subtitle into shorter lines."
                                                  : "Shorten the prompt or split the subtitle.");
    tokens.resize(count);
    // Tokenizing the prefix alone can change the final merged token. Retain
    // only tokens that are identical in the complete, chat-templated input.
    size_t fixedCount = 0, reusable = 0;
    const auto at = input.find(prompt);
    if (at != string::npos && prefix_budget(q) != 0) {
        Tokens prefix(tokens.size() + 8);
        int length = llama_tokenize(vocab, input.data(), int(at + fixed.size()), prefix.data(),
                                    int(prefix.size()), true, true);
        if (length > 0) {
            prefix.resize(length);
            fixedCount = reusable_prefix(prefix, tokens);
            reusable = fixedCount;
            if (fixedCount && fixedCount < max_prefix_tokens && !cue.previous.empty()) {
                prefix.resize(tokens.size() + 8);
                int beforeCue = int(at + prompt.size() - cue.text.size());
                length = llama_tokenize(vocab, input.data(), beforeCue, prefix.data(), int(prefix.size()), true, true);
                if (length > 0) {
                    prefix.resize(length);
                    reusable = std::max(fixedCount, reusable_prefix(prefix, tokens));
                }
            }
        }
    }
    return {std::move(tokens), fixedCount, fixedCount ? hash_text(fixed + target + ":" + style) : "", reusable};
}

static string finish_line(string output) {
    auto marker = output.rfind("</think>");
    if (marker != string::npos)
        output.erase(0, marker + 8);
    output.erase(0, output.find_first_not_of(" \n\r\t"));
    if (!output.empty())
        output.erase(output.find_last_not_of(" \n\r\t") + 1);
    require(!output.empty() && output.find("<think>") == string::npos, "No valid translation generated");
    return output;
}

// Each cue gets an independent sequence ID and position counter. Only the
// active sequences are submitted on subsequent steps, so EOS may differ.
Lines decode_lines(TranslationState &state, const std::vector<EncodedLine> &inputs, Job &job) {
    auto ctx = state.context.get();
    auto vocab = llama_model_get_vocab(state.model.get());
    auto memory = llama_get_memory(ctx);
    auto &cache = state.prefix;
    const auto &first = inputs.front();
    const bool hybrid = llama_model_is_hybrid(state.model.get()) || llama_model_is_recurrent(state.model.get());
    const bool eligible = llama_n_seq_max(ctx) == 1 &&
                          (!hybrid || (first.fixed >= 96 && !state.snapshotUnavailable));
    const size_t fixed = eligible ? first.fixed : 0;
    size_t retain = eligible && !hybrid ? first.reusable : fixed;
    size_t matched = fixed && cache.key == first.key
        ? std::min(retain, reusable_prefix(cache.tokens, first.tokens)) : 0;
    bool hit = matched >= fixed && fixed != 0;
    if (hit && !hybrid && matched < cache.tokens.size())
        hit = llama_memory_seq_rm(memory, 0, llama_pos(matched), -1);
    if (hit && hybrid) {
        const auto &data = cache.snapshot;
        hit = !data.empty() && llama_state_seq_set_data(ctx, data.data(), data.size(), 0) == data.size();
        if (!hit) state.snapshotUnavailable = true;
    }
    if (hit) hit = llama_memory_seq_pos_max(memory, 0) == llama_pos(matched - 1);
    if (!hit) {
        cache = {};
        llama_memory_clear(memory, true);
    }
    job.reused = hit ? matched : 0;
    job.prefilled = 0;
    for (auto &line : inputs) job.prefilled += line.tokens.size();
    job.prefilled -= job.reused;
    auto batch = own(llama_batch_ext_init(ctx), llama_batch_ext_free);
    auto sampler = own(llama_sampler_init_greedy(), llama_sampler_free);
    const int count = int(inputs.size());
    Lines outputs(count);
    std::vector<llama_pos> pos(count, 0);
    std::vector<int> index(count, -1);
    std::vector<llama_token> next(count);
    auto append = [&](int seq, llama_token token) {
        int i = llama_batch_ext_add_token(batch.get(), seq, token);
        require(i >= 0 && llama_batch_ext_set_pos(batch.get(), i, &pos[seq]), "Unable to prepare subtitle input");
        ++pos[seq];
        index[seq] = i;
    };
    auto decode = [&] {
        job.check();
        for (int i : index)
            if (i >= 0)
                require(llama_batch_ext_set_output_logits(batch.get(), i, true), "Unable to prepare translation output");
        require(!llama_process(ctx, LLAMA_PROCESS_TYPE_DECODE, batch.get()), "Translation interrupted", "translation_interrupted");
        llama_batch_ext_clear(batch.get());
    };
    pos[0] = llama_pos(job.reused);
    if (!hit && fixed && hybrid && !state.snapshotUnavailable) {
        // Snapshot only static instructions, before submitting any cue or history.
        for (size_t i = 0; i < fixed; ++i) append(0, first.tokens[i]);
        decode();
        auto bytes = llama_state_seq_get_size(ctx, 0);
        if (bytes && bytes <= state.budget) {
            try {
                cache.snapshot.resize(bytes);
                if (llama_state_seq_get_data(ctx, cache.snapshot.data(), bytes, 0) != bytes)
                    cache = {};
            } catch (const std::bad_alloc &) {
                cache = {};
            }
        }
        // Avoid splitting every subsequent prefill on models over the RAM budget.
        if (cache.snapshot.empty()) state.snapshotUnavailable = true;
    }
    // Groups fit in one logical batch. A long standalone cue can span several.
    for (int seq = 0; seq < count; ++seq) {
        auto &tokens = inputs[seq].tokens;
        for (size_t i = pos[seq]; i < tokens.size(); ++i) {
            if (i && i % 512 == 0) decode();
            append(seq, tokens[i]);
        }
    }
    decode();
    std::array<char, 16384> buf;
    for (int step = 0;; ++step) {
        job.check();
        bool more = false;
        for (int seq = 0; seq < count; ++seq) {
            if (index[seq] < 0)
                continue;
            auto token = llama_sampler_sample(sampler.get(), ctx, index[seq]);
            if (llama_vocab_is_eog(vocab, token)) {
                index[seq] = -1;
                outputs[seq] = finish_line(std::move(outputs[seq]));
                continue;
            }
            int len = llama_token_to_piece(vocab, token, buf.data(), buf.size(), 0, false);
            require(len >= 0 && step < 239, "Incomplete translation. Try again.");
            outputs[seq].append(buf.data(), len);
            next[seq] = token;
            more = true;
        }
        if (!more) {
            // The active job may reuse history, never the cue or generated text.
            bool keep = retain && (hybrid ? !cache.snapshot.empty()
                                          : llama_memory_seq_rm(memory, 0, llama_pos(retain), -1));
            if (keep && (!hit || cache.tokens.size() != retain)) {
                cache.bytes = hybrid ? cache.snapshot.size() : llama_state_seq_get_size(ctx, 0);
                if (cache.bytes > state.budget && retain > fixed) {
                    retain = fixed;
                    keep = llama_memory_seq_rm(memory, 0, llama_pos(fixed), -1);
                    cache.bytes = keep ? llama_state_seq_get_size(ctx, 0) : 0;
                }
                keep = cache.bytes > 0 && cache.bytes <= state.budget;
            }
            if (hybrid || !keep) llama_memory_clear(memory, false);
            if (!keep) cache = {};
            else {
                cache.tokens.assign(first.tokens.begin(), first.tokens.begin() + retain);
                cache.instructions = fixed;
                cache.key = first.key;
            }
            job.prefixBytes = cache.bytes;
            return outputs;
        }
        for (int seq = 0; seq < count; ++seq)
            if (index[seq] >= 0)
                append(seq, next[seq]);
        decode();
    }
}

} // namespace kt
#endif
