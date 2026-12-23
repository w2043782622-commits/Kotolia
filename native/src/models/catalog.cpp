#include "catalog.hpp"
#include "data.hpp"

namespace kt {
const J &prompts() {
    static const J data = J::parse(translation_templates);
    return data;
}

const J &catalog() {
    static const J data = J::parse(manifest);
    return data;
}
const J &model(const string &id) {
    for (auto &m : catalog()["models"])
        if (m["id"] == id)
            return m;
    throw Failure("model_unknown", "Model not found");
}

const J &vad_model(const J &request) {
    const auto &vad = model(request.value("vad", catalog()["defaults"].at("defaultVadId").get<string>()));
    require(vad["category"] == "vad", "Model not found", "model_unknown");
    return vad;
}

// Both clients use the same order, device eligibility and download total.
J model_packs(const J &models) {
    J packs = J::array();
    for (const auto &pack : catalog()["modelPacks"]) {
        J members = J::array();
        int64_t bytes = 0;
        for (const auto &id : pack.at("models")) {
            for (const auto &m : models) {
                if (m["id"] != id || m.value("unavailable", false)) continue;
                members.push_back({{"id", id}, {"category", m["category"]}, {"name", m["name"]}});
                if (!m.at("ready").get<bool>()) bytes += m.at("size").get<int64_t>();
                break;
            }
        }
        if (members.size() == pack["models"].size())
            packs.push_back({{"id", pack["id"]}, {"members", members}, {"downloadBytes", bytes}});
    }
    return packs;
}
} // namespace kt
