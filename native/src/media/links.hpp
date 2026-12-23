#pragma once
#include "core.hpp"

namespace kt {
bool valid_path(const string &path);
bool web(const string &url);
bool media_source(const string &url);
string stableUrl(const string &url);
void rememberLink(const string &key, const string &url);
void restoreLinks(J &items, const string &prefix);
} // namespace kt
