#include "diagnostics/log.hpp"
#include "models/catalog.hpp"
#include "models/install.hpp"
#include "job.hpp"
#include "separation.hpp"
#include <onnxruntime_cxx_api.h>
#include <algorithm>
#include <cmath>
#include <map>
#include <numeric>

namespace kt {
namespace {
using Samples = std::vector<float>;
constexpr int samplesPerMs = 16;

double dot(const Samples &a, const Samples &b) {
    return std::inner_product(a.begin(), a.end(), b.begin(), 0.0);
}
struct Separator {
    Ort::Env env{ORT_LOGGING_LEVEL_ERROR, "kotolia"};
    Ort::Session session{nullptr};

    explicit Separator(const string &root) {
        const auto &defaults = catalog()["defaults"];
        const auto &weights = model(defaults.at("separationId"));
        const auto path = model_dir(root, weights) + "/" +
                          str(weights.at("artifacts").at(0).at("installedFiles").at(0), "path");
        Ort::SessionOptions options;
        options.SetIntraOpNumThreads(2);
        options.SetInterOpNumThreads(1);
        options.DisableCpuMemArena();
        options.DisableMemPattern();
        session = Ort::Session(env, path.c_str(), options);
    }

    DualTracks split(const float *pcm, int count, Job &job) {
        job.check();
        // Align the encoder stride and leave brief silence at the window edges.
        Samples input(((count + 3200 + 255) / 256) * 256);
        std::copy_n(pcm, count, input.data() + 1600);
        auto info = Ort::MemoryInfo::CreateCpu(OrtArenaAllocator, OrtMemTypeDefault);
        int64_t shape[] = {1, int64_t(input.size())};
        auto tensor = Ort::Value::CreateTensor<float>(info, input.data(), input.size(), shape, 2);
        const char *in[] = {"mixture"}, *out[] = {"sources"};
        auto result = [&] {
            Ort::RunOptions options;
            Job::OnCancel cancel(job, [&] {
                try { options.SetTerminate(); }
                catch (const Ort::Exception &) { /* The job flag still prevents publication. */ }
            });
            try {
                return session.Run(options, in, &tensor, 1, out, 1);
            } catch (const Ort::Exception &) {
                job.check();
                throw;
            }
        }();
        job.check();
        // SepClean returns one channel-major tensor, including both padded edges.
        const auto meta = result.front().GetTensorTypeAndShapeInfo();
        require(meta.GetElementType() == ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT &&
                    meta.GetShape() == std::vector<int64_t>{1, 2, shape[1]},
                "Unexpected separator output layout");
        const auto *sources = result.front().GetTensorData<float>();
        DualTracks tracks;
        for (int i = 0; i < 2; ++i) {
            const auto *start = sources + i * input.size() + 1600;
            tracks[i].assign(start, start + count);
        }
        return filter_tracks(pcm, count, std::move(tracks));
    }
};

std::vector<int> candidates(const std::vector<Voice> &people, int64_t start, int64_t end) {
    std::map<int, int64_t> last;
    int64_t shared = 0;
    for (auto &v : people) {
        if (v.start >= end) break;
        if (v.end <= start || v.speaker < 0) continue;
        for (auto [id, stop] : last)
            if (id != v.speaker)
                shared = std::max(shared, std::min({end, v.end, stop}) - std::max(start, v.start));
        last[v.speaker] = std::max(last[v.speaker], v.end);
        if (last.size() > 2) return {};
    }
    if (last.size() != 2 || shared < 320) return {};
    return {last.begin()->first, last.rbegin()->first};
}
} // namespace

Split make_separator(const string &root, Job &job) {
    job.check();
    auto engine = std::make_shared<Separator>(root);
    return [engine, &job](const float *pcm, int count) { return engine->split(pcm, count, job); };
}

DualTracks filter_tracks(const float *pcm, int count, DualTracks tracks) {
    if (count <= 0) return {};
    const double original = std::inner_product(pcm, pcm + count, pcm, 0.);
    if (!std::isfinite(original) || original <= 0) return {};
    for (auto &track : tracks) {
        if (track.size() != size_t(count)) return {};
        double power = dot(track, track);
        if (!std::isfinite(power) || power < original * .003 || power < 1e-6) return {};
        double gain = std::sqrt(original / power);
        for (auto &s : track) s = std::clamp(float(s * gain), -1.f, 1.f);
    }
    // Estimate each output's gain against the original mixture. Restore a
    // small fraction of the unassigned signal to retain weak consonants
    // without strongly reintroducing the other speaker.
    auto &a = tracks[0], &b = tracks[1];
    const double aa = dot(a, a), bb = dot(b, b), ab = dot(a, b);
    const double det = aa * bb - ab * ab;
    if (det <= .36 * aa * bb) return {};
    double ax = std::inner_product(a.begin(), a.end(), pcm, 0.);
    double bx = std::inner_product(b.begin(), b.end(), pcm, 0.);
    double gainA = (ax * bb - bx * ab) / det, gainB = (bx * aa - ax * ab) / det;
    if (std::min(std::abs(gainA), std::abs(gainB)) < .08) return {};
    for (int i = 0; i < count; ++i) {
        double residual = pcm[i] - gainA * a[i] - gainB * b[i];
        a[i] = float(gainA * a[i] + .25 * residual);
        b[i] = float(gainB * b[i] + .25 * residual);
    }
    return tracks;
}

void separate_turns(const string &root, const Samples &pcm, const std::vector<Voice> &people,
                    const SpeakerReferences &refs, const Embed &embed, Split &split,
                    const std::vector<J> &rows, Job &job, Recognize recognize, Publish publish, bool identify) {
    bool unavailable = job.separationFailed;
    auto attempt = [&](const J &row) -> J {
        int64_t start = row.at("start"), end = row.at("end");
        if (!row.value("overlap", 0) || end - start < 800 || end - start > 8000 ||
            start < 0 || end > int64_t(pcm.size() / samplesPerMs)) return {};
        auto ids = candidates(people, start, end);
        if (ids.empty()) return {};
        job.check();
        job.phase = "separate";
        if (!split) split = make_separator(root, job);
        const int count = int(end - start) * samplesPerMs;
        auto tracks = split(pcm.data() + start * samplesPerMs, count);
        if (tracks[0].size() != size_t(count) || tracks[1].size() != size_t(count)) return {};
        double score[2][2]{};
        DualTracks voices;
        for (int i = 0; i < 2; ++i) {
            job.check();
            voices[i] = embed(tracks[i].data(), count);
            if (voices[i].empty()) return {};
            for (int j = 0; j < 2; ++j) {
                const auto ref = refs.find(ids[j]);
                if (ref != refs.end()) score[i][j] = cosine(voices[i], ref->second);
            }
        }
        const bool haveBoth = refs.count(ids[0]) && refs.count(ids[1]);
        // A new voice can enter mid-sentence. Without both reference clips,
        // insist on independent signals and distinct embeddings. Neither
        // separated output is used to enroll a new voice.
        if (!haveBoth && (std::abs(cosine(tracks[0], tracks[1])) > .35 ||
                          cosine(voices[0], voices[1]) > .5)) return {};
        int first = score[0][0] + score[1][1] >= score[0][1] + score[1][0] ? 0 : 1;
        for (int i = 0; i < 2; ++i) {
            const int side = first ^ i;
            if (haveBoth) {
                if (!(score[side][i] > .25 && score[side][i] - score[side][1-i] > .06)) return {};
            } else if (refs.count(ids[i])) {
                if (!(score[side][i] > .4 && score[side][i] - score[1-side][i] > .12)) return {};
            }
        }
        J pair = J::array();
        for (int i = 0; i < 2; ++i) {
            int side = first ^ i;
            job.check();
            auto [transcript, language] = recognize(tracks[side].data(), count);
            if (transcript.empty() || (i && transcript == pair[0]["text"])) return {};
            J next = row;
            if (identify) set_speaker(next, ids[i]);
            next["text"] = transcript;
            next["lang"] = language; // The original mix can have a different dominant language.
            pair.push_back(std::move(next));
        }
        return pair;
    };
    // Re-recognize the uncovered speech rather than slicing text by character
    // count. Publish the replacement only after every piece is accounted for.
    auto intervals = [&](const J &row) -> J {
        const int64_t start = row.at("start"), end = row.at("end");
        if (!row.value("overlap", 0) || start < 0 || end > int64_t(pcm.size() / samplesPerMs)) return {};
        std::vector<std::pair<int64_t, int64_t>> spans;
        std::map<int, int64_t> stops;
        for (const auto &v : people) {
            if (v.speaker < 0 || v.end <= start || v.start >= end) continue;
            const auto from = std::max(start, v.start);
            for (auto [id, stop] : stops) {
                const auto to = std::min({end, stop, v.end});
                if (id == v.speaker || to <= from) continue;
                if (!spans.empty() && spans.back().second >= from)
                    spans.back().second = std::max(spans.back().second, to);
                else spans.emplace_back(from, to);
            }
            stops[v.speaker] = std::max(stops[v.speaker], v.end);
        }
        J output = J::array();
        int64_t cursor = start;
        auto plain = [&](int64_t until) {
            if (until <= cursor) return true;
            job.check();
            auto [text, lang] = recognize(pcm.data() + cursor * samplesPerMs, int((until - cursor) * samplesPerMs));
            if (text.empty()) return false;
            output.push_back({{"start", cursor}, {"end", until}, {"text", text}, {"lang", lang}});
            return true;
        };
        for (auto [from, to] : spans) {
            const auto chunks = (to - from + 7999) / 8000;
            for (int64_t n = chunks; n > 0; --n) {
                job.check();
                const auto until = from + (to - from) / n;
                J piece = row;
                piece["start"] = from;
                piece["end"] = until;
                auto pair = attempt(piece);
                if (pair.is_array()) {
                    if (!plain(from)) return {};
                    for (auto &line : pair) output.push_back(std::move(line));
                    cursor = until;
                }
                from = until;
            }
        }
        if (output.empty() || !plain(end)) return {};
        return output;
    };
    for (auto &row : rows) {
        job.check();
        J pair;
        if (!unavailable) {
            try {
                pair = identify ? attempt(row) : intervals(row);
            } catch (const Ort::Exception &) {
                unavailable = true;
            } catch (const std::runtime_error &) {
                job.check();
                unavailable = true;
            }
        }
        job.check();
        if (unavailable) {
            if (!job.separationFailed) diagnostics::separation_failed();
            job.separationFailed = true;
        }
        if (!identify && !pair.is_array() && row.contains("overlap")) {
            auto mixed = row;
            mixed.erase("overlap");
            publish(mixed);
        } else publish(pair.is_array() ? pair : row);
    }
}
} // namespace kt
