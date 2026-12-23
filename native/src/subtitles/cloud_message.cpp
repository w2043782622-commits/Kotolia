#include "cloud.hpp"
#include "hash.hpp"
#include "models/catalog.hpp"
#include <algorithm>
#include <array>
#include <cctype>
#include <set>

namespace kt {
namespace {
constexpr auto invalid = "Check the service URL and model name.";
constexpr auto extraError = "Use a JSON object without reserved request fields.";
constexpr auto invalidReply = "The service did not return a complete translation.";

string trim(string text) {
    auto pos = text.find_first_not_of(" \n\r\t");
    if (pos == string::npos) return "";
    return text.substr(pos, text.find_last_not_of(" \n\r\t") - pos + 1);
}

// Keep provider extensions scoped to sampling and output preferences. Do not
// allow a second transport, arbitrary tools or alternate user messages.
void validate_options(const J &value, int depth = 0) {
    static const std::set<string> managed{
        "model", "messages", "message", "input", "prompt", "instructions", "system", "user",
        "authorization", "api_key", "apikey", "api-key", "key", "token", "access_token",
        "base_url", "url", "baseurl", "api_base", "x-api-key", "credentials", "authentication",
        "endpoint", "headers", "tools", "tool_choice", "functions", "function_call", "tool_calls",
        "extra_headers", "web_search", "parallel_tool_calls", "api_key_path", "cookie", "cookies",
        "stream", "stream_options", "thinking", "reasoning", "reasoning_effort",
        "modalities", "audio", "prediction", "store", "web_search_options", "n"};
    require(depth <= 6, extraError, "cloud_options");
    if (value.is_object()) {
        for (const auto &entry : value.items()) {
            auto key = entry.key();
            std::transform(key.begin(),key.end(),key.begin(),[](unsigned char c) { return std::tolower(c); });
            require(!key.empty(), extraError, "cloud_options");
            if (auto reserved = managed.find(key); reserved != managed.end())
                throw Failure("cloud_options", extraError, reserved->c_str());
            validate_options(entry.value(), depth + 1);
        }
    } else if (value.is_array()) {
        for (const auto &item : value) validate_options(item, depth + 1);
    }
}

// Platform parsers differ on trailing commas, non-standard literals and
// duplicate keys. Hash and send exactly the object validated at setup.
J parse_options(const J &q) {
    if (!q.contains("extraText")) return q.value("extra", J::object());
    require(!q.contains("extra") && q.at("extraText").is_string(), extraError, "cloud_options");
    const auto raw = str(q, "extraText");
    require(raw.size() <= 8192 && raw.find('\0') == string::npos, extraError, "cloud_options");
    if (trim(raw).empty()) return J::object();
    std::array<std::set<string>, 8> keys;
    return J::parse(raw, [&](int depth, J::parse_event_t event, J &node) {
        require(depth >= 0 && size_t(depth) < keys.size(), extraError, "cloud_options");
        if (event == J::parse_event_t::object_start) {
            require(size_t(depth + 1) < keys.size(), extraError, "cloud_options");
            keys[depth + 1].clear();
        } else if (event == J::parse_event_t::key) {
            require(keys[depth].insert(node.get<string>()).second, extraError, "cloud_options");
        }
        return true;
    }, false);
}

J response(const J &body) {
    require(body.is_object() && body.contains("choices") && body["choices"].is_array() &&
            !body["choices"].empty(), invalidReply, "cloud_reply");
    const auto &first = body["choices"][0];
    const auto reason = str(first, "finish_reason");
    require((reason.empty() || reason == "stop") && first.contains("message"), invalidReply, "cloud_reply");
    auto text = trim(str(first.at("message"), "content"));
    // Some compatible providers prepend reasoning blocks instead of returning
    // a separate field. No reasoning (including an unfinished block) is a cue.
    while (text.rfind("<think>", 0) == 0) {
        auto end = text.find("</think>");
        require(end != string::npos, invalidReply, "cloud_reply");
        text = trim(text.substr(end + 8));
    }
    require(!text.empty() && text.size() <= 16384 && text.find('\0') == string::npos &&
            text.find("<think>") == string::npos && text.find("</think>") == string::npos,
            invalidReply, "cloud_reply");
    return {{"text", text}};
}
} // namespace

J cloud_message(const J &q) {
    const auto op = str(q, "op");
    if (op == "cloudReply") {
        require(q.contains("body"), invalidReply, "cloud_reply");
        return response(q.at("body"));
    }
    const auto name = trim(str(q, "model"));
    require(!name.empty() && name.size() <= 256 &&
            name.find_first_of("\r\n\t") == string::npos && name.find('\0') == string::npos,
            invalid, "cloud_profile");
    auto body = parse_options(q);
    require(body.is_object() && body.dump().size() <= 8192, extraError, "cloud_options");
    validate_options(body);
    const auto options = body;
    body["model"] = name;
    const bool deepseek = q.value("deepseek", false);
    const bool thinking = q.value("thinking", false);
    if (deepseek) body["thinking"] = {{"type", thinking ? "enabled" : "disabled"}};
    else if (thinking) body["reasoning_effort"] = "medium";
    if (op == "cloudProfile") {
        const auto endpoint = str(q,"endpoint");
        require(endpoint.size() > 8 && endpoint.size() <= 2048 && endpoint.rfind("https://",0) == 0 &&
                endpoint[8] != '/' && endpoint.find_first_of(" \r\n\t@?#\\") == string::npos &&
                endpoint.find('\0') == string::npos, invalid, "cloud_profile");
        return {{"revision", hash_text(endpoint + "\n" + body.dump())}, {"extra", options}};
    }
    const auto &templates = prompts();
    const auto &languages = templates.at("languages");
    const auto target = q.value("target","zh-CN");
    const auto style = str(q,"style");
    const auto text = str(q,"text");
    const auto previous = str(q,"previous");
    const auto extra = trim(str(q,"translationPrompt"));
    require(!text.empty() && text.size() <= 16384 && previous.size() <= 1800 && extra.size() <= 1024,
            "Shorten the prompt or split the subtitle.", "invalid_prompt");
    string instruction = templates.at(style == "literal" || style == "compact" ? style : "natural");
    instruction.replace(instruction.find("{language}"), 10,
                        languages.at(languages.contains(target) ? target : "zh-CN").get<string>());
    instruction = (extra.empty() ? str(templates, "faithful") : extra) + "\n" + instruction;
    string input = previous.empty() ? text : str(templates, "previous") + previous + "\n\n" + text;
    body["messages"] = J::array({{{"role","system"},{"content",instruction}},
                                 {{"role","user"},{"content",input}}});
    return {{"body",body}};
}
} // namespace kt
