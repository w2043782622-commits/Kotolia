#pragma once
#include "core.hpp"
#include <algorithm>
#include <set>
#include <vector>

namespace kt {

// Neighboring local windows both decode 1.6 seconds on either side of their
// shared boundary. Pick the same quiet 200 ms interval on an absolute grid.
inline int quiet_boundary(const std::vector<float> &pcm, int nominal) {
    const int size = int(pcm.size());
    int best = std::clamp(nominal, 0, size);
    double lowest = 1e30;
    for (int delta = -1400; delta <= 1400; delta += 40) {
        int center = nominal + delta * 16;
        if (center < 1600 || center + 1600 > size) continue;
        double energy = 0;
        for (int i = center - 1600; i < center + 1600; ++i)
            energy += pcm[i] * pcm[i];
        // Prefer a nearby pause when several candidates are quiet.
        double score = (energy + 0.0001) * (1 + delta * delta / 1960000.0);
        if (score < lowest) {
            best = center;
            lowest = score;
        }
    }
    return best;
}

// The rows include previously translated cues. Their source text remains useful
// after seeking and when resuming an unfinished translation.
inline string previous_lines(const J &rows, size_t index, int limit) {
    string history;
    if (!index || !limit)
        return history;
    auto start = rows[index].at("start").get<int64_t>();
    for (int i = 0; i < limit && index; ++i) {
        const auto &prev = rows[--index];
        auto end = prev.at("end").get<int64_t>();
        if (end > start || start - end > 10000)
            break;
        start = prev.at("start").get<int64_t>();
        auto text = str(prev, "text");
        std::replace(text.begin(), text.end(), '\n', ' ');
        std::replace(text.begin(), text.end(), '\r', ' ');
        if (text.empty())
            continue;
        if (history.size() + text.size() + 1 > 1800)
            break;
        history = history.empty() ? text : text + "\n" + history;
    }
    return history;
}

class TranslationQueue {
    const J &rows;
    std::set<size_t> pending;
    std::vector<int64_t> ends;

  public:
    explicit TranslationQueue(const J &source) : rows(source) {
        int64_t end = 0;
        for (size_t i = 0; i < rows.size(); ++i) {
            end = std::max(end, rows[i].at("end").get<int64_t>());
            ends.push_back(end);
            if (!rows[i].value("cached", 0))
                pending.insert(i);
        }
    }
    size_t size() const { return pending.size(); }
    // Prioritize active overlapping speakers, then upcoming cues. When
    // everything ahead is ready, backfill the skipped part of the film.
    std::vector<size_t> next(int64_t position, size_t width) {
        std::vector<size_t> group;
        auto first = std::upper_bound(ends.begin(), ends.end(), position) - ends.begin();
        auto it = pending.lower_bound(first);
        while (it != pending.end() && rows[*it].at("end").get<int64_t>() <= position)
            ++it;
        const bool backfill = it == pending.end();
        if (backfill) it = pending.begin();
        while (it != pending.end() && group.size() < width) {
            if (!backfill && rows[*it].at("end").get<int64_t>() <= position) {
                ++it;
                continue;
            }
            group.push_back(*it);
            it = pending.erase(it);
        }
        return group;
    }
};
} // namespace kt
