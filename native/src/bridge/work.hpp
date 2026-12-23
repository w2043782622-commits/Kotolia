#pragma once
#include "job.hpp"
#include <mutex>

namespace kt {
// The app has one active inference/maintenance job. Preview downloads
// own independent Jobs. Keep cancellation and cursor ownership together.
class Work {
    std::unique_lock<std::mutex> lock;
public:
    Work();
    ~Work();
    Job &job() const;
    void follow(const J &request, bool translating = false);
    static J control(const string &op, const J &q);
};
} // namespace kt
