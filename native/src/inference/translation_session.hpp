#pragma once
#include "job.hpp"
#include "diagnostics/log.hpp"
#include "core.hpp"
#include <algorithm>
#include <vector>

namespace kt {
constexpr size_t max_prefix_tokens = 256;
constexpr size_t mib = 1024 * 1024;
constexpr int64_t max_prefix_mib = 256;

inline size_t prefix_budget(const J &request) {
    const auto limit = request.value("prefixCacheMiB", int64_t(64));
    return size_t(std::clamp<int64_t>(limit, 0, max_prefix_mib)) * mib;
}

inline size_t reusable_prefix(const std::vector<int32_t> &fixed, const std::vector<int32_t> &input) {
    if (input.empty()) return 0;
    const auto limit = std::min({max_prefix_tokens, fixed.size(), input.size() - 1});
    size_t n = 0;
    while (n < limit && fixed[n] == input[n]) ++n;
    return n;
}

// Retry only the unpublished input. Replaying the caller would repeat DB writes or
// consume the same live audio twice. Destroy the accelerator before loading CPU.
template<class Input = string, class Output = Input, class Factory>
std::function<Output(const Input &)> translation_session(Job &job, string backend, Factory create) {
    return [&job, backend = std::move(backend), create = std::move(create),
            active = std::function<Output(const Input &)>{}](const Input &text) mutable {
        job.check();
        try {
            if (!active)
                active = create(backend);
            return active(text);
        } catch (const std::invalid_argument &) {
            throw; // Input validation is independent of the compute device.
        } catch (const std::exception &) {
            job.check();
            if (backend == "cpu")
                throw;
            active = {};
            backend = "cpu";
            job.cpuFallback = true;
            diagnostics::cpu_fallback();
            active = create(backend);
            return active(text);
        }
    };
}
} // namespace kt
