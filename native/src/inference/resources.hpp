#pragma once
#include "models/catalog.hpp"
#include "models/install.hpp"
#include "core.hpp"
#include <memory>

namespace kt {
template <class T, class D> auto own(T *p, D destroy) {
    require(p != nullptr, "Check model files and available memory.", "model_initialization_failed");
    return std::unique_ptr<T, D>(p, destroy);
}
inline string folder(const string &root, const string &id, const string &category) {
    const auto &m = model(id);
    require(m["category"] == category && ready(root, m), "Download this model first — " + str(m, "name"), "model_required");
    return model_dir(root, m) + "/";
}
} // namespace kt
