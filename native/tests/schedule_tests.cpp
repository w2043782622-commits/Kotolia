#include "kotolia_schedule.h"
#include "json.hpp"
#include <fstream>
#include <cstdio>
#include <cstdlib>
#include <memory>
#include <vector>

namespace {
using Plan = std::unique_ptr<kt_schedule, decltype(&kt_schedule_destroy)>;

void check(bool ok, const char *description) {
    if (!ok) {
        std::fprintf(stderr, "Caption schedule: %s\n", description);
        std::abort();
    }
}

void check_independent_tasks() {
    constexpr int count = 240;
    constexpr int64_t step = 30000;
    std::vector<int64_t> pairs;
    for (int i = 0; i < count; ++i) {
        pairs.push_back(i * step);
        pairs.push_back((i + 1) * step);
    }
    Plan first(kt_schedule_create(pairs.data(), count), kt_schedule_destroy);
    Plan second(kt_schedule_create(pairs.data(), count), kt_schedule_destroy);
    check(first && second, "two independent schedules");
    // The caller can reuse the input buffer as soon as both schedules have copied it.
    pairs.assign(pairs.size(), 0);
    const int64_t cached[] = {0, step, 2 * step, (count - 1) * step};
    check(kt_schedule_commit(first.get(), 0, false, cached, 4) == count - 4, "first task cache");
    for (int i = 0; i < count; ++i) {
        // 137 is coprime to 240. Visit every window once with non-sequential seeks.
        const int target = (i * 137) % count;
        auto choice = kt_schedule_pick(second.get(), (target + 1) * step - 1, true);
        check(choice.index == target, "second task retains original indices");
        check(kt_schedule_commit(second.get(), target, false, nullptr, 0) == count - i - 1,
              "second task remaining count");
    }
    check(kt_schedule_pick(second.get(), 0, true).index == -1, "finished task stays finished");
    second.reset();
    check(kt_schedule_pick(first.get(), 0, false).index == 3, "first task cache survives other task");
    check(kt_schedule_pick(first.get(), (count - 1) * step, false).index == 3, "cached tail wraps");
}
}

void check_schedule(const std::string &path) {
    check_independent_tasks();
    const int64_t invalid[] = {0, 10, 9, 20};
    check(!kt_schedule_create(nullptr, 0), "empty plan");
    check(!kt_schedule_create(invalid, 2), "overlap");
    const auto cases = nlohmann::json::parse(std::ifstream(path));
    std::vector<int64_t> pairs;
    for (const auto &window : cases.at("windows")) {
        pairs.push_back(window.at("anchor"));
        pairs.push_back(window.at("end"));
    }
    check(pairs.size() == 6, "fixture must have three windows");
    Plan plan(kt_schedule_create(pairs.data(), 3), kt_schedule_destroy);
    check(bool(plan), "valid plan");
    auto pick = [&](int64_t position, bool interrupted = false) {
        return kt_schedule_pick(plan.get(), position, interrupted);
    };
    for (const auto &item : cases.at("choices"))
        check(pick(item.at("position")).index == item.at("index"), "shared choice fixture");
    auto first = pick(0);
    check(first.index == 0 && !first.next_end && first.defer_past, "no prefetch across gap");
    check(pick(14999).index == 0 && pick(15000).index == 1, "gap");
    auto middle = pick(44999);
    check(middle.index == 1 && middle.next_end == 60000 && middle.defer_past, "contiguous");
    check(pick(45000).index == 2 && !pick(45000).defer_past, "right endpoint");
    check(pick(60000).index == 0 && !pick(60000).defer_past, "wrap");
    check(kt_schedule_commit(plan.get(), 1, true, nullptr, 0) == 3, "deferred still pending");
    check(pick(37000).index == 2, "prioritize future before deferred translations");
    check(pick(37000, true).index == 1, "seek restores deferred work");
    check(kt_schedule_commit(plan.get(), 1, true, nullptr, 0) == 3, "deferred still pending");
    kt_schedule_commit(plan.get(), 2, false, nullptr, 0);
    check(pick(47000).index == 0, "wrap to pending work");
    kt_schedule_commit(plan.get(), 0, false, nullptr, 0);
    check(pick(47000).index == 1 && !pick(47000).defer_past, "backfill cannot defer its final window");
    check(kt_schedule_commit(plan.get(), 1, false, nullptr, 0) == 0, "last commit finishes immediately");
    check(pick(0).index == -1, "finished");

    plan.reset(kt_schedule_create(pairs.data(), 3));
    const int64_t cached[] = {45000, 0, 45000, 90000};
    check(kt_schedule_commit(plan.get(), 0, false, cached, 4) == 1, "unique cache hits");
    check(kt_schedule_commit(plan.get(), 0, false, nullptr, 0) == 1, "duplicate commit");
    check(pick(0).index == 1 && !pick(0).next_end, "cache ids, duplicates, unknown anchors");
    check(kt_schedule_commit(plan.get(), 1, false, nullptr, 0) == 0, "last commit finishes immediately");
    check(pick(0).index == -1, "all cached or finished");
    std::puts("Caption queue seek, interruption, cache, backfill and prefetch passed");
}
