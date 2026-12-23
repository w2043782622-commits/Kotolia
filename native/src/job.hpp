#pragma once
#include "core.hpp"
#include <atomic>
#include <functional>
#include <memory>
#include <mutex>

namespace kt {
struct Job {
    std::atomic<bool> cancel{false};
    std::atomic<int> percent{0};
    // Phase identifiers are string literals with process lifetime.
    std::atomic<const char *> phase{""};
    std::atomic<int64_t> processedMs{0}, totalMs{0};
    std::atomic<int64_t> readyWindowEnd{0};
    std::atomic<int> translated{0}, required{0};
    std::atomic<bool> firstTranslation{false};
    std::atomic<int64_t> playhead{0};
    bool separationFailed = false;
    bool cpuFallback = false;
    // Last inference counters, used by the native benchmark. Never log prompt contents.
    size_t prefilled = 0, reused = 0, prefixBytes = 0;
    void check() { require(!cancel, "Canceled", "cancelled"); }

    void requestCancel() {
        std::lock_guard lock(interruptMutex);
        if (!cancel.exchange(true) && interrupt) interrupt();
    }

    // Registration and cancellation share a lock so a late cancel cannot
    // touch destroyed runtime objects or miss the start of a blocking call.
    class OnCancel {
        Job &job;
    public:
        OnCancel(Job &job, std::function<void()> callback) : job(job) {
            std::lock_guard lock(job.interruptMutex);
            job.check();
            job.interrupt = std::move(callback);
        }
        ~OnCancel() {
            std::lock_guard lock(job.interruptMutex);
            job.interrupt = {};
        }
        OnCancel(const OnCancel &) = delete;
        OnCancel &operator=(const OnCancel &) = delete;
    };
private:
    std::mutex interruptMutex;
    std::function<void()> interrupt;
};
// Receives partial results while a job runs.
using Publish = std::function<void(const J &)>;
} // namespace kt
