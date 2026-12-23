#pragma once
#include "json.hpp"
#include <stdexcept>
#include <string>

namespace kt {
using J = nlohmann::json;
using std::string;
// The machine-readable code is independent of the user-facing English source string.
struct Failure : std::runtime_error {
    const char *code;
    // Optional public field names come only from a static allowlist, never payload values.
    const char *field;
    Failure(const char *code, const string &message, const char *field = nullptr)
        : std::runtime_error(message), code(code), field(field) {}
};
inline void require(bool valid, const string &message, const char *code = "core_failure") {
    if (!valid) throw Failure(code, message);
}
inline string str(const J &j, const char *key) {
    return j.contains(key) && j[key].is_string() ? j.at(key).get<string>() : "";
}
} // namespace kt
