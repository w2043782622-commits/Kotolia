#include "speaker_matches.hpp"
#include "models/catalog.hpp"
#include "job.hpp"
#include "resources.hpp"
#include "c-api.h"
#include <algorithm>
#include <cmath>
#include <numeric>
#include <set>

namespace kt {
namespace {
using Samples = std::vector<float>;
constexpr double accept = 0.65;
constexpr double gap = 0.08;
constexpr int maxReferenceMs = 5000;
constexpr int minReferenceMs = 900;
constexpr int enrollmentMs = 1500;

double dot(const Samples &a, const Samples &b) {
    return std::inner_product(a.begin(), a.end(), b.begin(), 0.0);
}

bool normalize(Samples &v) {
    const double length = std::sqrt(dot(v, v));
    if (!std::isfinite(length) || length < 1e-10) return false;
    for (auto &x : v) x = float(x / length);
    return true;
}

struct Candidate {
    int local = -1;
    Voiceprint observation;
    const Voiceprint *match = nullptr;
    double best = 0, runnerUp = 0;
    bool canEnroll = false;
};

// Clip every interval against all previous activity and the next start,
// ensuring no sample from a simultaneous speaker can influence a profile.
std::map<int, std::vector<Voice>> independent(const std::vector<Voice> &people, int64_t from, int64_t to) {
    std::map<int, std::vector<Voice>> result;
    int64_t prior = from;
    for (size_t i = 0; i < people.size(); ++i) {
        auto v = people[i];
        v.start = std::max(v.start, prior);
        prior = std::max(prior, v.end);
        v.end = std::min(v.end, to);
        if (i + 1 < people.size()) v.end = std::min(v.end, people[i + 1].start);
        if (v.speaker >= 0 && v.end - v.start >= minReferenceMs)
            result[v.speaker].push_back(v);
    }
    for (auto &[id, intervals] : result)
        std::stable_sort(intervals.begin(), intervals.end(), [](auto &a, auto &b) {
            return a.end - a.start > b.end - b.start;
        });
    return result;
}

void merge(Voiceprint &into, const Voiceprint &add) {
    if (!into.weight) {
        into = add;
        return;
    }
    // This is a weighted mean of unit vectors. Only normalize for comparison.
    const auto combined = into.weight + add.weight;
    for (size_t i = 0; i < into.mean.size(); ++i)
        into.mean[i] += float(double(add.weight) / combined * (add.mean[i] - into.mean[i]));
    into.weight = combined;
    into.samples += add.samples;
    if (add.end - add.start > into.end - into.start) {
        into.start = add.start;
        into.end = add.end;
    }
}
} // namespace

double cosine(const Samples &a, const Samples &b) {
    if (a.size() != b.size() || a.empty()) return 0;
    return dot(a, b) / std::max(1e-12, std::sqrt(dot(a, a) * dot(b, b)));
}

Embed make_embedder(const string &root) {
    auto path = folder(root, catalog()["defaults"]["diarizationId"], "diarization") +
                "3dspeaker_speech_campplus_sv_zh_en_16k-common_advanced.onnx";
    SherpaOnnxSpeakerEmbeddingExtractorConfig config{path.c_str(), 2, 0, "cpu"};
    std::shared_ptr<const SherpaOnnxSpeakerEmbeddingExtractor> model(
        SherpaOnnxCreateSpeakerEmbeddingExtractor(&config), SherpaOnnxDestroySpeakerEmbeddingExtractor);
    require(bool(model), "Unable to load voiceprint model");
    return [model](const float *samples, int count) -> Samples {
        auto raw = SherpaOnnxSpeakerEmbeddingExtractorCreateStream(model.get());
        std::unique_ptr<const SherpaOnnxOnlineStream, decltype(&SherpaOnnxDestroyOnlineStream)>
            stream(raw, SherpaOnnxDestroyOnlineStream);
        if (!stream) return {};
        SherpaOnnxOnlineStreamAcceptWaveform(raw, 16000, samples, count);
        SherpaOnnxOnlineStreamInputFinished(raw);
        if (!SherpaOnnxSpeakerEmbeddingExtractorIsReady(model.get(), raw)) return {};
        auto data = SherpaOnnxSpeakerEmbeddingExtractorComputeEmbedding(model.get(), raw);
        std::unique_ptr<const float, decltype(&SherpaOnnxSpeakerEmbeddingExtractorDestroyEmbedding)>
            owner(data, SherpaOnnxSpeakerEmbeddingExtractorDestroyEmbedding);
        if (!data) return {};
        return Samples(data, data + SherpaOnnxSpeakerEmbeddingExtractorDim(model.get()));
    };
}

SpeakerMatches match_speakers(std::vector<Voice> &people, const SpeechSlice &slice,
                              const std::vector<Voiceprint> &known, int &next,
                              const Embed &embed, Job &job) {
    auto solos = independent(people, slice.begin / 16, slice.end / 16);
    auto withContext = independent(people, 0, int64_t(slice.pcm.size() / 16));
    std::vector<Candidate> candidates;
    std::set<int> local;
    for (const auto &v : people) {
        if (v.speaker < 0 || !local.insert(v.speaker).second) continue;
        auto &c = candidates.emplace_back();
        c.local = v.speaker;
        const bool own = !solos[v.speaker].empty();
        for (auto interval : own ? solos[v.speaker] : withContext[v.speaker]) {
            job.check();
            const int ms = int(std::min<int64_t>(maxReferenceMs, interval.end - interval.start));
            if (c.observation.samples == 3 || (c.observation.samples && ms < enrollmentMs)) break;
            const auto *pcm = slice.pcm.data() + interval.start * 16;
            const int n = ms * 16;
            if (std::inner_product(pcm, pcm + n, pcm, 0.0) < n * 1e-6) continue;
            auto vector = embed(pcm, n);
            if (!normalize(vector)) continue;
            if (c.observation.samples && cosine(c.observation.mean, vector) < accept) continue;
            const int64_t start = slice.baseMs + interval.start;
            merge(c.observation, {-1, std::move(vector), ms, 1, start, start + ms});
        }
        if (!c.observation.weight) continue;
        // Guard bands let a neighboring window identify a speaker but must
        // never count the same samples toward the persisted average twice.
        c.canEnroll = own && c.observation.weight >= enrollmentMs;
        for (const auto &profile : known) {
            const double score = cosine(c.observation.mean, profile.mean);
            if (score > c.best) {
                c.runnerUp = c.best;
                c.best = score;
                c.match = &profile;
            } else c.runnerUp = std::max(c.runnerUp, score);
        }
    }
    job.check();
    std::stable_sort(candidates.begin(), candidates.end(), [](auto &a, auto &b) { return a.best > b.best; });
    std::map<int, int> assigned;
    std::set<int> used;
    SpeakerMatches result;
    for (auto &c : candidates) {
        const bool reliable = c.match && c.best >= accept && c.best - c.runnerUp >= gap &&
                              used.insert(c.match->speaker).second;
        // Uncertain identities receive a new run-local label without an
        // enrollment. A false match must not permanently contaminate a voice.
        const int id = reliable ? c.match->speaker : next++;
        assigned[c.local] = id;
        if (!c.observation.weight) continue;
        result.references[id] = c.observation.mean;
        if (!c.canEnroll || !(c.best < 0.5 || (reliable && c.best >= accept + gap))) continue;
        auto updated = reliable ? *c.match : Voiceprint{};
        merge(updated, c.observation);
        updated.speaker = id;
        result.updates.push_back(std::move(updated));
    }
    for (auto &v : people)
        if (v.speaker >= 0) v.speaker = assigned.at(v.speaker);
    return result;
}
} // namespace kt
