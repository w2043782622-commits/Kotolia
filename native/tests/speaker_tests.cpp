#include "inference/speaker_matches.hpp"
#include "job.hpp"
#include <algorithm>
#include <cmath>
#include <iostream>
#include <limits>

using namespace kt;

namespace {
using Audio = std::vector<float>;
using Span = std::pair<int64_t, int64_t>;

Span owned(const SpeechSlice &slice) {
    return {slice.baseMs + slice.begin / 16, slice.throughMs()};
}

void long_audio() {
    const Audio block(16000, .1f);
    for (int seconds : {3599, 3600, 3601, 7200}) {
        int64_t processed = 0;
        int windows = 0;
        SpeechWindows buffer({}, [&](const SpeechSlice &slice) {
            require(slice.pcm.size() <= SpeechWindows::maxFrames, "Unbounded PCM");
            auto [first, end] = owned(slice);
            require(first == processed && end > first, "Gap or duplicate");
            processed = end;
            ++windows;
        });
        for (int i = 0; i < seconds; ++i) buffer.append(1000 * i, block.data(), int(block.size()), false);
        buffer.finish();
        require(processed == seconds * 1000, "Long recording lost its tail");
        if (seconds == 7200) require(windows == 240, "Unexpected two-hour window count");
    }
}

void playback_hour_boundary() {
    constexpr int64_t hour = 3600000;
    for (auto duration : {hour - 1000, hour, hour + 1000}) {
        auto cursor = hour - SpeechWindows::widthMs;
        for (auto start = cursor; start < duration; start += SpeechWindows::widthMs) {
            const auto end = std::min(duration, start + SpeechWindows::widthMs);
            const auto base = start - SpeechWindows::marginMs;
            const auto stop = std::min(duration, end + SpeechWindows::marginMs);
            Audio pcm((stop - base) * 16, .1f);
            SpeechWindows window({0, start, end < duration ? end : 0, true}, [&](const SpeechSlice &slice) {
                const auto span = owned(slice);
                require(span.first == cursor && span.second == end, "Playback cut changed the final second");
                cursor = span.second;
            });
            window.append(base, pcm.data(), int(pcm.size()), false);
            window.finish();
        }
        require(cursor == duration, "Playback lost its final interval");
    }
}

void shared_boundaries() {
    Audio source(16 * 66000, .15f);
    std::fill(source.begin() + 16 * 28800, source.begin() + 16 * 29400, 0.f);
    std::fill(source.begin() + 16 * 60400, source.begin() + 16 * 61200, 0.f);
    auto collect = [&](SpeechCuts cuts, int from, int to) {
        std::vector<Span> spans;
        SpeechWindows windows(cuts, [&](const SpeechSlice &slice) { spans.push_back(owned(slice)); });
        windows.append(from, source.data() + from * 16, (to - from) * 16, false);
        windows.finish();
        return spans;
    };
    const auto manual = collect({}, 0, 66000);
    require(manual.size() == 3 && manual[0].second == manual[1].first &&
                manual[1].second == manual[2].first, "Window boundaries disagree");
    require(manual[1].first < 29400 && manual[1].second > 60400, "Ignored quiet cut");
    const auto watch = collect({0, 30000, 60000, true}, 28400, 61600);
    require(watch.size() == 1 && watch[0] == manual[1], "Out-of-order watch drifted from manual");
    const auto resume = collect({manual[0].second}, int(manual[0].second) - 1600, 66000);
    require(resume == std::vector<Span>(manual.begin() + 1, manual.end()), "Resume duplicated samples");
    const auto resumeLate = collect({manual[1].second}, int(manual[1].second) - 1600, 66000);
    require(resumeLate.size() == 1 && resumeLate[0] == manual.back(), "Late cut lost the tail");
    std::vector<Span> parts;
    SpeechWindows gaps({}, [&](const SpeechSlice &slice) { parts.push_back(owned(slice)); });
    gaps.append(2100, source.data(), 16000, false);
    gaps.append(12500, source.data(), 32000, true);
    gaps.finish();
    require(parts == std::vector<Span>{{2100, 3100}, {12500, 14500}}, "PTS gap collapsed");
}

void cross_window_identity() {
    Job job;
    Audio pcm(16000 * 6, .2f);
    std::fill(pcm.begin() + 3 * 16000, pcm.end(), -.2f);
    SpeechSlice slice{pcm, 30000, 0, int(pcm.size())};
    auto embed = [](const float *v, int) { return *v > 0 ? Audio{3, 0} : Audio{0, 4}; };
    int next = 0;
    std::vector<Voice> first{{0, 3500, 0}, {2500, 6000, 1}};
    auto a = match_speakers(first, slice, {}, next, embed, job);
    require(a.updates.size() == 2 && next == 2 && a.updates[0].weight == 2500 &&
                a.updates[0].start == 30000 && a.updates[1].start == 33500,
            "Contaminated enrollment or wrong PTS");
    std::vector<Voice> second{{0, 2500, 1}, {3500, 6000, 0}};
    auto b = match_speakers(second, slice, a.updates, next, embed, job);
    require(second[0].speaker == 0 && second[1].speaker == 1 && next == 2 &&
                b.updates[0].samples == 2 && b.updates[0].weight == 5000,
            "Swapped local numbers did not preserve identity");
    std::vector<Voice> margin{{0, 2000, 0}};
    auto c = match_speakers(margin, {pcm, 60000, 32000, int(pcm.size())}, b.updates, next, embed, job);
    require(margin[0].speaker == 0 && c.updates.empty(), "Recounted a previous clip");
    auto identical = [](const float *, int) { return Audio{1, 0}; };
    auto d = match_speakers(second, slice, b.updates, next, identical, job);
    require(second[0].speaker != second[1].speaker && d.updates.size() == 1, "Identity collision");
    std::vector<Voice> ambiguous{{100, 2500, 2}};
    auto e = match_speakers(ambiguous, slice, b.updates, next,
                            [](const float *, int) { return Audio{1, 1}; }, job);
    require(ambiguous[0].speaker >= 2 && e.updates.empty(), "Ambiguous match changed profile");
    std::vector<Voice> brief{{0, 500, 0}};
    auto f = match_speakers(brief, slice, b.updates, next, embed, job);
    require(f.updates.empty(), "Enrolled a short interjection");
    auto distorted = [](const float *, int) { return Audio{4, 3}; };
    auto g = match_speakers(ambiguous, slice, a.updates, next, distorted, job);
    require(g.updates.size() == 1 && g.updates[0].samples == 2 &&
                std::abs(g.updates[0].mean[0] - (2500. + .8 * 2400) / 4900.) < 1e-5,
            "Window weight lost or mean renormalized");
}

void dual_track_validation() {
    // The weaker voice is 12 dB below the main one. Both networks can
    // change output order, polarity and gain during inference.
    const Audio mix{.25f, .15f, -.15f, -.25f};
    const Audio main{-.5f, -.5f, .5f, .5f}, weak{.025f, -.025f, .025f, -.025f};
    auto split = [&](DualTracks pair) {
        return filter_tracks(mix.data(), int(mix.size()), std::move(pair));
    };
    auto valid = split({weak, main});
    require(valid[0].size() == 4 && valid[1].size() == 4 &&
                std::abs(valid[0][0] - .05f) < 1e-5 && std::abs(valid[1][0] - .2f) < 1e-5,
            "Lost weak speech or failed to restore the original gain");
    require(split({main, main})[0].empty(), "Duplicate tracks accepted");
    require(split({main, Audio(4, 0.f)})[0].empty(), "Silent track accepted");
    require(split({main, Audio(4, .03f)})[0].empty(), "Unrelated component accepted");
    require(split({main, Audio(3, .1f)})[0].empty(), "Truncated track accepted");
    auto broken = weak;
    broken[2] = std::numeric_limits<float>::quiet_NaN();
    require(split({main, broken})[0].empty(), "Non-finite track accepted");
    require(filter_tracks(broken.data(), int(broken.size()), {main, weak})[0].empty(),
            "Non-finite source accepted");
}

void overlap_without_enrollment() {
    const std::vector<Voice> people{{0, 2000, 0}, {0, 2000, 1}};
    const std::vector<J> rows{{{"start", 0}, {"end", 2000}, {"overlap", 1}, {"text", "mixed"}}};
    Audio pcm(32000, .1f);
    Job job;
    Split split = [](const float *, int n) {
        std::array<Audio, 2> tracks{Audio(n, .1f), Audio(n, -.1f)};
        for (int i = 1; i < n; i += 2) tracks[1][i] = .1f;
        return tracks;
    };
    auto embed = [](const float *v, int) { return *v > 0 ? Audio{1, 0} : Audio{0, 1}; };
    auto recognize = [](const float *v, int) -> Transcript {
        return *v > 0 ? Transcript{"Hello", "en"} : Transcript{"こんにちは", "ja"};
    };
    J result;
    auto store = [&](const J &value) { result = value; };
    separate_turns("", pcm, people, {}, embed, split, rows, job, recognize, store);
    require(result.is_array() && result.size() == 2 && result[0]["lang"] != result[1]["lang"],
            "Unknown pair lost");
    separate_turns("", pcm, people, {}, embed, split, rows, job, recognize, store, false);
    require(result.size() == 2 && !result[0].contains("speaker") && !result[1].contains("speaker") &&
                result[0]["text"] != result[1]["text"] && result[0]["lang"] != result[1]["lang"] &&
                result[0]["start"] == result[1]["start"] && result[0]["end"] == result[1]["end"],
            "Anonymous overlap lost one track or invented a speaker identity");
    separate_turns("", pcm, people, {{0, {0, 1}}}, embed, split, rows, job, recognize, store);
    require(result[0]["text"] == "こんにちは" && result[1]["text"] == "Hello", "Guest displaced known speaker");
    separate_turns("", pcm, people, {}, embed, split, rows, job,
                   [](const float *, int) -> Transcript { return {"Duplicate", "en"}; }, store);
    require(result == rows.front(), "Duplicate output replaced mixed text");
    Split truncated = [](const float *, int n) { return DualTracks{Audio(n), Audio(n - 1)}; };
    separate_turns("", pcm, people, {}, embed, truncated, rows, job, recognize, store);
    require(result == rows.front() && !job.separationFailed, "Rejected signal marked the whole model broken");
    Audio longMix(13 * 16000, .1f);
    const std::vector<J> longRows{{{"start", 0}, {"end", 13000}, {"overlap", 1}, {"text", "mix"}}};
    separate_turns("", longMix, {{0, 13000, 0}, {5000, 7000, 1}}, {}, embed, split,
                   longRows, job, recognize, store, false);
    require(result.size() == 4 && result[0]["end"] == 5000 && result[1]["start"] == 5000 &&
            result[2]["end"] == 7000 && result[3]["start"] == 7000 && result[3]["end"] == 13000,
            "Partial overlap did not preserve surrounding speech");
    separate_turns("", pcm, people, {}, embed, truncated, rows, job, recognize, store, false);
    require(!result.contains("overlap") && result["text"] == "mixed", "Unsplit cue advertised as a pair");
    Job damaged;
    Split unavailable = [](const float *, int) -> DualTracks { throw std::runtime_error("Unavailable"); };
    separate_turns("", pcm, people, {}, embed, unavailable, rows, damaged, recognize, store);
    require(result == rows.front() && damaged.separationFailed, "Failed separator reported success");
    result = nullptr;
    try {
        separate_turns("", pcm, people, {}, embed, split, rows, job, [&](const float *, int) -> Transcript {
            job.cancel = true;
            return {"Canceled", "en"};
        }, store);
        require(false, "Canceled pair returned success");
    } catch (const Failure &f) {
        require(string(f.code) == "cancelled" && result.is_null(), "Published a partial pair");
    }
}
} // namespace

int main() {
    long_audio();
    playback_hour_boundary();
    shared_boundaries();
    cross_window_identity();
    dual_track_validation();
    overlap_without_enrollment();
    std::cout << "Speaker recognition tests passed\n";
}
