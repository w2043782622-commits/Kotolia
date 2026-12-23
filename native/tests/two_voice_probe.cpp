// Private benchmark. The candidate path never enters the app's JSON API.
#include "inference/recognition.hpp"
#include "hash.hpp"
#include "models/catalog.hpp"
#include "models/install.hpp"
#include "job.hpp"
#include "inference/resources.hpp"
#include "inference/speaker_matches.hpp"
#include "c-api.h"
#include <onnxruntime_cxx_api.h>
#include <algorithm>
#include <chrono>
#include <cmath>
#include <fstream>
#include <iostream>
#include <numeric>
extern "C" {
#include <libswresample/swresample.h>
}

namespace {
using namespace kt;
using Audio = std::vector<float>;
using Clock = std::chrono::steady_clock;
constexpr int frames = 79872;
constexpr char candidateHash[] = "3fa85c7bb2537ced4bb7acb2ea91255c7d6b222fd3d0fae5088e8a3999a963fd";
constexpr char cleanHash[] = "22185d8e13bf5251c0eeab09e52099ac76c063cd9a5e5df1f5c242f535f6f151";
constexpr char mossHash[] = "1776c854784a2400feb7582ac4e9f922073cd706cb4fd216c98abad937d642b1";
constexpr char sepformerHash[] = "57c178deed0aa6001a17d28f69178f0d8fdec730abb46b7cc6fbcc8e62f0df64";

double elapsed(Clock::time_point start) {
    return std::chrono::duration<double>(Clock::now() - start).count();
}

Audio resample(const Audio &input, int from, int to) {
    AVChannelLayout mono = AV_CHANNEL_LAYOUT_MONO;
    SwrContext *ctx = nullptr;
    const auto status = swr_alloc_set_opts2(&ctx, &mono, AV_SAMPLE_FMT_FLT, to,
                                            &mono, AV_SAMPLE_FMT_FLT, from, 0, nullptr);
    auto owner = own(ctx, [](SwrContext *s) { swr_free(&s); });
    require(status >= 0 && ctx && swr_init(ctx) >= 0, "Resampler setup failed");
    const int count = int(input.size()) * to / from;
    Audio output(count);
    const auto *src = reinterpret_cast<const uint8_t *>(input.data());
    auto *dest = reinterpret_cast<uint8_t *>(output.data());
    int n = swr_convert(ctx, &dest, count, &src, int(input.size()));
    require(n >= 0, "Resampling failed");
    dest = reinterpret_cast<uint8_t *>(output.data() + n);
    require(n == count || swr_convert(ctx, &dest, count - n, nullptr, 0) == count - n, "Short resample");
    return output;
}

struct Candidate {
    Ort::Env env{ORT_LOGGING_LEVEL_ERROR, "dual-voice-test"};
    Ort::Session session{nullptr};
    bool narrowband;
    bool legacy;
    explicit Candidate(const char *path) {
        Job job;
        const auto hash = hash_file(path, job);
        narrowband = hash == sepformerHash;
        legacy = hash == mossHash;
        require(narrowband || legacy || hash == candidateHash || hash == cleanHash, "Unexpected candidate checksum");
        Ort::SessionOptions options;
        options.SetIntraOpNumThreads(2);
        options.SetInterOpNumThreads(1);
        options.DisableCpuMemArena();
        options.DisableMemPattern();
        session = Ort::Session(env, path, options);
    }

    DualTracks run(const float *pcm, int count) {
        // Use the very same padding and gain checks as the catalog model.
        Audio input((count + 3200 + 255) / 256 * 256);
        std::copy_n(pcm, count, input.data() + 1600);
        if (narrowband) input = resample(input, 16000, 8000);
        auto info = Ort::MemoryInfo::CreateCpu(OrtArenaAllocator, OrtMemTypeDefault);
        const int64_t shape[] = {1, int64_t(input.size())};
        auto tensor = Ort::Value::CreateTensor<float>(info, input.data(), input.size(), shape, 2);
        if (legacy) {
            const char *in[] = {"inputs"}, *out[] = {"spk0", "spk1"};
            auto result = session.Run(Ort::RunOptions{nullptr}, in, &tensor, 1, out, 2);
            DualTracks tracks;
            for (int i = 0; i < 2; ++i) {
                require(result[i].GetTensorTypeAndShapeInfo().GetElementCount() >= size_t(count + 1600),
                        "Short legacy output");
                const auto *start = result[i].GetTensorData<float>() + 1600;
                tracks[i].assign(start, start + count);
            }
            return filter_tracks(pcm, count, std::move(tracks));
        }
        const char *in[] = {"mixture"}, *out[] = {"sources"};
        auto result = session.Run(Ort::RunOptions{nullptr}, in, &tensor, 1, out, 1);
        const auto meta = result.front().GetTensorTypeAndShapeInfo();
        std::vector<int64_t> layout{1, 2, shape[1]};
        if (narrowband) std::swap(layout[1], layout[2]);
        require(meta.GetElementType() == ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT &&
                    meta.GetShape() == layout, "Unexpected output layout");
        const auto *src = result.front().GetTensorData<float>();
        DualTracks tracks;
        for (int i = 0; i < 2; ++i) {
            if (narrowband) {
                Audio side(input.size());
                for (size_t j = 0; j < side.size(); ++j) side[j] = src[2 * j + i];
                auto wide = resample(side, 8000, 16000);
                tracks[i].assign(wide.begin() + 1600, wide.begin() + 1600 + count);
                continue;
            }
            const auto *start = src + i * input.size() + 1600;
            tracks[i].assign(start, start + count);
        }
        return filter_tracks(pcm, count, std::move(tracks));
    }
};

Recognize make_asr(const string &root) {
    const auto dir = folder(root, "sensevoice-small-int8", "asr");
    const auto tokens = dir + "tokens.txt", model = dir + "model.int8.onnx";
    SherpaOnnxOfflineRecognizerConfig c{};
    c.feat_config.sample_rate = 16000;
    c.feat_config.feature_dim = 80;
    c.decoding_method = "greedy_search";
    c.max_active_paths = 4;
    c.model_config.num_threads = 2;
    c.model_config.provider = "cpu";
    c.model_config.tokens = tokens.c_str();
    c.model_config.sense_voice = {model.c_str(), "auto", 1};
    std::shared_ptr<const SherpaOnnxOfflineRecognizer> asr(
        SherpaOnnxCreateOfflineRecognizer(&c), SherpaOnnxDestroyOfflineRecognizer);
    require(bool(asr), "SenseVoice unavailable");
    return [asr](const float *pcm, int count) -> Transcript {
        auto stream = own(SherpaOnnxCreateOfflineStream(asr.get()), SherpaOnnxDestroyOfflineStream);
        SherpaOnnxAcceptWaveformOffline(stream.get(), 16000, pcm, count);
        SherpaOnnxDecodeOfflineStream(asr.get(), stream.get());
        auto r = own(SherpaOnnxGetOfflineStreamResult(stream.get()), SherpaOnnxDestroyOfflineRecognizerResult);
        return {r->text ? r->text : "", r->lang ? r->lang : ""};
    };
}

double si_sdr(const Audio &reference, const Audio &estimate) {
    const auto avg = [](const Audio &x) { return std::accumulate(x.begin(), x.end(), 0.) / x.size(); };
    const double x0 = avg(reference), y0 = avg(estimate);
    double xy = 0, xx = 0, yy = 0;
    for (size_t i = 0; i < reference.size(); ++i) {
        const double x = reference[i] - x0, y = estimate[i] - y0;
        xx += x * x;
        yy += y * y;
        xy += x * y;
    }
    const double r = xy * xy / std::max(1e-30, xx * yy);
    return 10 * std::log10(std::max(1e-15, r) / std::max(1e-15, 1 - r));
}

// Gold boundaries and permutation are available only in this diagnostic arm.
J direct(const string &path, Split &network, const Recognize &asr, const Embed &embed) {
    std::ifstream input(path + ".f32", std::ios::binary);
    DualTracks source{Audio(frames), Audio(frames)};
    for (auto &samples : source)
        require(bool(input.read(reinterpret_cast<char *>(samples.data()), frames * sizeof(float))),
                "Incomplete synthetic fixture");
    if (!network) {
        J texts = J::array();
        for (auto &samples : source) texts.push_back(asr(samples.data(), frames).text);
        return {{"split", 0.}, {"accepted", true}, {"texts", texts}};
    }
    Audio mix(frames);
    for (int i = 0; i < frames; ++i) mix[i] = source[0][i] + source[1][i];
    // Optional third channel for a controlled background. Score against
    // the same two dry utterances, never against the noisy input.
    if (input.peek() != std::ifstream::traits_type::eof()) {
        Audio bed(frames);
        require(bool(input.read(reinterpret_cast<char *>(bed.data()), frames * sizeof(float))),
                "Incomplete background");
        for (int i = 0; i < frames; ++i) mix[i] += bed[i];
    }
    const auto started = Clock::now();
    auto signals = network(mix.data(), frames);
    J result{{"attempts", 1}, {"split", elapsed(started)}, {"accepted", !signals[0].empty()}};
    if (signals[0].empty()) return result;
    auto quality = [&](int flip) {
        double sum = 0;
        for (int i = 0; i < 2; ++i)
            sum += si_sdr(source[i], signals[flip ^ i]) - si_sdr(source[i], mix);
        return sum / 2;
    };
    const auto same = quality(0), swapped = quality(1);
    result["improvement"] = std::max(same, swapped);
    result["texts"] = J::array();
    for (int i = 0; i < 2; ++i)
        result["texts"].push_back(asr(signals[i ^ (swapped > same)].data(), frames).text);
    // Replay the exact tracks through production reference-free validation,
    // without paying for a second pass through the separation network.
    constexpr int ms = frames / 16;
    const std::vector<Voice> people{{0, ms, 0}, {0, ms, 1}};
    const std::vector<J> rows{{{"start", 0}, {"end", ms}, {"overlap", 1}, {"text", "mix"}}};
    Job job;
    Split replay = [&](const float *, int) { return signals; };
    separate_turns("", mix, people, {}, embed, replay, rows, job, asr,
                   [&](const J &value) { result["anonymousPair"] = value.is_array(); });
    require(!job.separationFailed, "Reference-free check failed");
    return result;
}

J integrated(const string &root, const string &path, Split &network) {
    Job job;
    SpeakerSession session;
    int attempts = 0, valid = 0;
    double splitTime = 0;
    session.split = [&](const float *pcm, int count) {
        ++attempts;
        auto start = Clock::now();
        auto tracks = network(pcm, count);
        splitTime += elapsed(start);
        if (!tracks[0].empty()) ++valid;
        return tracks;
    };
    J rows = J::array();
    session.commit = [&](const SpeakerBatch &batch) {
        for (const auto &row : batch.rows) rows.push_back(row);
    };
    J request{{"op", "asr"}, {"model", "sensevoice-small-int8"}, {"language", "auto"},
              {"speakers", true}, {"separate", bool(network)}};
    auto start = Clock::now();
    transcribe(root, path + ".mp4", request, job, {}, {-1, 0, 0}, &session);
    require(!job.separationFailed, "Backend failed instead of rejecting a candidate");
    return {{"rows", rows}, {"seconds", elapsed(start)}, {"attempts", attempts},
            {"passed", valid}, {"split", splitTime}};
}
} // namespace

int main(int argc, char **argv) try {
    using namespace kt;
    if (argc != 4) return 2;
    const string root = argv[1], backend = argv[2], mode = argv[3];
    const auto start = Clock::now();
    Split split;
    Job separatorJob;
    if (backend == "clean") {
        const auto &m = model(catalog()["defaults"]["separationId"]);
        const auto file = model_dir(root, m) + "/" + str(m.at("artifacts").at(0).at("installedFiles").at(0), "path");
        require(hash_file(file, separatorJob) == cleanHash,
                "Unexpected baseline checksum");
        split = make_separator(root, separatorJob);
    } else if (backend != "off" && backend != "dry") {
        const auto file = backend == "moss" ? root + "/models/mossformer2-ss-16k-int8/"
            "abd8b1268dfded6b0e972ddae4c2dd6a3faf4f8a/model.int8.onnx" : backend;
        auto engine = std::make_shared<Candidate>(file.c_str());
        split = [engine](const float *pcm, int n) { return engine->run(pcm, n); };
    }
    std::cout << J{{"load", elapsed(start)}}.dump() << std::endl;
    require((mode == "integrated" && backend != "dry") || (mode == "direct" && backend != "off"),
            "Invalid mode");
    Recognize asr;
    Embed embed;
    if (mode == "direct") {
        asr = make_asr(root);
        if (split) embed = make_embedder(root);
    }
    string name;
    while (std::getline(std::cin, name)) {
        require(name.find_first_not_of("abcdefghijklmnopqrstuvwxyz0123456789-") == string::npos,
                "Invalid fixture name");
        const auto path = root + "/media/" + name;
        const auto result = mode == "direct" ? direct(path, split, asr, embed) : integrated(root, path, split);
        std::cout << result.dump() << std::endl;
    }
    return 0;
} catch (const std::exception &) {
    std::cerr << "Probe failed. Check the pinned weights, host runtime and fixture files.\n";
    return 1;
}
