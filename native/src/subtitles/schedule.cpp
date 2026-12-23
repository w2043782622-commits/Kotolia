#include "kotolia_schedule.h"
#include <algorithm>
#include <memory>
#include <vector>

namespace {
enum class State { pending, deferred, done };
struct Window {
    int64_t start, end;
    State state = State::pending;
};
} // namespace

struct kt_schedule {
    std::vector<Window> windows;
    int pending = 0;
    int deferred = 0;

    void requeue() {
        for (auto &window : windows)
            if (window.state == State::deferred) window.state = State::pending;
        pending += deferred;
        deferred = 0;
    }

    void finish(Window &window) {
        if (window.state == State::pending) --pending;
        if (window.state == State::deferred) --deferred;
        window.state = State::done;
    }
};

kt_schedule *kt_schedule_create(const int64_t *pairs, int32_t count) {
    if (!pairs || count <= 0) return nullptr;
    try {
        auto plan = std::make_unique<kt_schedule>();
        plan->windows.reserve(count);
        int64_t previous = 0;
        for (int i = 0; i < count; ++i, pairs += 2) {
            if (pairs[0] < previous || pairs[1] <= pairs[0]) return nullptr;
            plan->windows.push_back({pairs[0], pairs[1]});
            previous = pairs[1];
        }
        plan->pending = count;
        return plan.release();
    } catch (...) {
        return nullptr;
    }
}

void kt_schedule_destroy(kt_schedule *schedule) { delete schedule; }

kt_window_choice kt_schedule_pick(kt_schedule *schedule, int64_t position, int interrupted) {
    if (!schedule) return {-1, 0, 0};
    if (schedule->deferred && (!schedule->pending || interrupted)) schedule->requeue();
    if (!schedule->pending) return {-1, 0, 0};
    const auto &windows = schedule->windows;
    const auto pending = [](const Window &window) { return window.state == State::pending; };
    auto start = std::upper_bound(windows.begin(), windows.end(), position,
        [](int64_t ms, const Window &window) { return ms < window.end; });
    auto current = std::find_if(start, windows.end(), pending);
    if (current == windows.end()) current = std::find_if(windows.begin(), start, pending);
    const auto next = std::find_if(current + 1, windows.end(), pending);
    const bool later = next != windows.end();
    return {static_cast<int32_t>(current - windows.begin()), later && current->end > position,
            later && next->start == current->end ? next->end : 0};
}

int32_t kt_schedule_commit(kt_schedule *schedule, int32_t index, int deferred,
                        const int64_t *completed_anchors, int32_t completed_count) {
    if (!schedule) return 0;
    auto &windows = schedule->windows;
    if (index < 0 || static_cast<size_t>(index) >= windows.size() || windows[index].state != State::pending)
        return schedule->pending + schedule->deferred;
    auto &current = windows[index];
    schedule->finish(current);
    if (deferred) {
        current.state = State::deferred;
        ++schedule->deferred;
    }
    // Only the selected version's completed set can skip pending translations.
    for (int i = 0; completed_anchors && i < completed_count; ++i) {
        const int64_t anchor = completed_anchors[i];
        auto found = std::lower_bound(windows.begin(), windows.end(), anchor,
            [](const Window &window, int64_t ms) { return window.start < ms; });
        if (found != windows.end() && found->start == anchor) schedule->finish(*found);
    }
    return schedule->pending + schedule->deferred;
}
