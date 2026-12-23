#pragma once
#include "core.hpp"
#include <algorithm>
#include <string_view>

namespace kt {

// Narrow offline fallback for the three supported languages. Prefer the ASR
// label for Han-only Japanese and Latin text. Uncertain mixed cues go to MT.
inline bool already_in_target(const string &text, const string &target, const string &hint = "") {
    if (hint.rfind("track:",0) == 0 && hint.size() > 6)
        return hint.substr(6) == target.substr(0,target.find('-'));
    bool han = false, kana = false, latin = false;
    for (size_t pos = 0; pos < text.size();) {
        const auto ch = static_cast<unsigned char>(text[pos]);
        size_t next = pos + 1;
        while (next < text.size() && (text[next] & 0xc0) == 0x80) ++next;
        std::string_view c(text.data() + pos, next - pos);
        pos = next;
        if (ch < 128) {
            if ((ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z')) latin = true;
        } else if ((c >= "一" && c <= "鿿") || (c >= "㐀" && c <= "䶿")) {
            han = true;
        } else if ((c >= "ぁ" && c <= "ゖ") || (c >= "ァ" && c <= "ヺ") || (c >= "ｦ" && c <= "ﾝ")) {
            kana = true;
        } else if ((c >= "\u3000" && c <= "〿") || (c >= "！" && c <= "＠") ||
                   (c >= "‐" && c <= "\u205f") || c == "ー" || c == "・" || c == "～" || c == "♪") {
            continue;
        } else {
            return false;
        }
    }
    if (latin && (han || kana)) return false;
    if (kana) return target == "ja";
    if (han) {
        if (hint == "ja" || hint == "<|ja|>") return target == "ja";
        return target == "zh-CN" || target == "zh-TW";
    }
    if (latin) return target == "en" && (hint.empty() || hint == "auto" || hint == "en" || hint == "<|en|>");
    return true; // Numbers and punctuation are independent of the language.
}

// Bilingual files set both languages in one cue, one below the other. The
// line in the target language already is the translation of its neighbour.
inline bool carries_target(const string &text, const string &target, const string &hint = "") {
    if (already_in_target(text, target, hint)) return true;
    bool translated = false, foreign = false;
    for (size_t start = 0; start < text.size();) {
        const auto end = std::min(text.find('\n', start), text.size());
        const auto line = text.substr(start, end - start);
        start = end + 1;
        // Lines without letters say nothing about either language.
        if (already_in_target(line, "", "")) continue;
        (already_in_target(line, target) ? translated : foreign) = true;
    }
    return translated && foreign;
}

} // namespace kt
