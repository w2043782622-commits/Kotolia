#include "recognition.hpp"
#include "models/catalog.hpp"
#include "media/input.hpp"
#include "network/stream.hpp"
#include "job.hpp"
#include "resources.hpp"
#include "speaker_matches.hpp"
#include "kotolia_audio.h"
#include "c-api.h"
#include <array>
#include <fstream>
#include <future>
#include <algorithm>
#include <cmath>

namespace kt {
void set_speaker(J &row, int speaker) {
    static constexpr const char *palette[] = {"#5E8BFF", "#F0B44A", "#39C59E", "#E85D75", "#9E7BFF", "#4CC9F0"};
    row["speaker"] = "Speaker " + std::to_string(speaker + 1);
    row["color"] = palette[speaker % 6];
}

namespace {
auto diarizer(const string &root) {
    auto dir = folder(root, catalog()["defaults"]["diarizationId"], "diarization");
    auto seg = dir + "model.onnx", emb = dir + "3dspeaker_speech_campplus_sv_zh_en_16k-common_advanced.onnx";
    SherpaOnnxOfflineSpeakerDiarizationConfig c{};
    c.segmentation.pyannote.model = seg.c_str();
    c.segmentation.num_threads = c.embedding.num_threads = 2;
    c.segmentation.provider = c.embedding.provider = "cpu";
    c.embedding.model = emb.c_str();
    c.clustering.num_clusters = -1;
    c.clustering.threshold = 0.5f;
    c.min_duration_on = 0.2f;
    c.min_duration_off = 0.5f;
    return own(SherpaOnnxCreateOfflineSpeakerDiarization(&c), SherpaOnnxDestroyOfflineSpeakerDiarization);
}

std::vector<Voice> speakers(const SherpaOnnxOfflineSpeakerDiarization *engine,
                            const std::vector<float> &audio, Job &job) {
    job.check();
    auto result = own(SherpaOnnxOfflineSpeakerDiarizationProcess(engine, audio.data(), audio.size()),
                      SherpaOnnxOfflineSpeakerDiarizationDestroyResult);
    job.check();
    int n = SherpaOnnxOfflineSpeakerDiarizationResultGetNumSegments(result.get());
    std::vector<Voice> output;
    if (n > 0) {
        auto list = own(SherpaOnnxOfflineSpeakerDiarizationResultSortByStartTime(result.get()),
                        SherpaOnnxOfflineSpeakerDiarizationDestroySegment);
        for (int i = 0; i < n; ++i) {
            auto &s = list.get()[i];
            output.push_back({std::llround(s.start * 1000), std::llround(s.end * 1000), s.speaker});
        }
    }
    return output;
}
void label(J &row, const std::vector<Voice> &people, bool identify) {
    int64_t score = 0, start = row["start"], end = row["end"];
    int64_t previousEnd = 0;
    int previous = -1;
    for (auto &s : people) {
        if (s.start >= end)
            break;
        auto overlap = std::min(end, s.end) - std::max(start, s.start);
        if (overlap <= 0 || s.speaker < 0)
            continue;
        if (s.speaker != previous && previousEnd > std::max(start, s.start))
            row["overlap"] = 1;
        previous = s.speaker;
        previousEnd = s.end;
        if (identify && overlap > score) {
            score = overlap;
            set_speaker(row, s.speaker);
        }
    }
}

class SpeakerAnalysis {
    const string &root;
    SpeakerSession &session;
    Job &job;
    decltype(diarizer(root)) detector{nullptr, SherpaOnnxDestroyOfflineSpeakerDiarization};
    Embed embed;

public:
    SpeakerAnalysis(const string &root, SpeakerSession &session, Job &job)
        : root(root), session(session), job(job) {}

    std::vector<Voice> detect(const SpeechSlice &slice) {
        job.check();
        // Re-running diarization on a cropped pair loses the solo context on
        // both sides. Reuse its two anonymous intervals and validate both
        // separated signals as usual before either transcript can be used.
        if (session.knownOverlap) {
            const auto start = slice.begin / 16, end = slice.end / 16;
            return {{start, end, 0}, {start, end, 1}};
        }
        if (!detector) detector = diarizer(root);
        return speakers(detector.get(), slice.pcm, job);
    }

    void process(const SpeechSlice &slice, std::vector<J> rows, bool enhance, bool overlapOnly,
                 const Recognize &recognize, std::future<std::vector<Voice>> &activity) {
        SpeakerBatch batch;
        batch.throughMs = slice.throughMs();
        if (!rows.empty() && (session.knownOverlap || slice.pcm.size() >= 16000)) {
            job.phase = "speakers";
            auto people = activity.valid() ? activity.get() : detect(slice);
            job.check();
            // Local activity IDs are enough to detect overlaps. Load the second
            // embedding model only if a split actually needs validation.
            const Embed validate = [&](const float *pcm, int count) {
                if (!embed) embed = make_embedder(root);
                return embed(pcm, count);
            };
            SpeakerMatches matched;
            if (!overlapOnly)
                matched = match_speakers(people, slice, session.known, session.next, validate, job);
            for (auto &row : rows) label(row, people, !overlapOnly);
            if (enhance || overlapOnly) {
                separate_turns(root, slice.pcm, people, matched.references, validate, session.split, rows, job, recognize,
                               [&](const J &value) {
                    if (value.is_array())
                        for (const auto &row : value) batch.rows.push_back(row);
                    else batch.rows.push_back(value);
                }, !overlapOnly);
            } else batch.rows = std::move(rows);
            // Ignore identities heard only in the margin, or for which no
            // recognized cue was actually emitted in the owned interval.
            for (auto &p : matched.updates) {
                const auto label = "Speaker " + std::to_string(p.speaker + 1);
                if (std::any_of(batch.rows.begin(), batch.rows.end(),
                                [&](const J &row) { return str(row, "speaker") == label; }))
                    batch.updates.push_back(std::move(p));
            }
        } else batch.rows = std::move(rows);
        for (auto &row : batch.rows) {
            row["start"] = row.at("start").get<int64_t>() + slice.baseMs;
            row["end"] = row.at("end").get<int64_t>() + slice.baseMs;
        }
        job.check();
        session.commit(batch);
        for (const auto &p : batch.updates) {
            auto it = std::find_if(session.known.begin(), session.known.end(),
                                   [&](const Voiceprint &v) { return v.speaker == p.speaker; });
            if (it == session.known.end()) session.known.push_back(p);
            else *it = p;
        }
    }
};
} // namespace

void transcribe(const string &root, const string &file, const J &q, Job &job, Publish publish,
                const MediaInput &source, SpeakerSession *session) {
    job.phase = "recognize";
    auto id = str(q, "model"), dir = folder(root, id, "asr");
    auto vadFile = folder(root, vad_model(q)["id"], "vad") + "silero_vad.onnx";
    bool live = str(q, "op") == "listen";
    const bool manual = str(q, "op") == "asr";
    const auto resumeMs = session ? session->resumeMs : 0;
    auto language = q.value("language", "auto");
    SherpaOnnxVadModelConfig v{};
    v.sample_rate = 16000;
    v.num_threads = 1;
    v.provider = "cpu";
    v.silero_vad = {vadFile.c_str(), 0.5f, 0.4f, 0.25f, 512, 8.f};
    auto vad = own(SherpaOnnxCreateVoiceActivityDetector(&v, 45), SherpaOnnxDestroyVoiceActivityDetector);
    SherpaOnnxOfflineRecognizerConfig c{};
    c.feat_config.sample_rate = 16000;
    c.feat_config.feature_dim = 80;
    c.decoding_method = "greedy_search";
    c.max_active_paths = 4;
    auto &m = c.model_config;
    m.num_threads = 2;
    m.provider = "cpu";
    auto path = dir + "model.int8.onnx", tokens = dir + "tokens.txt", encoder = dir + "encoder.int8.onnx",
         decoder = dir + "decoder.int8.onnx", conv = dir + "conv_frontend.onnx",
         tokenizer = dir + "tokenizer";
    if (id == "whisper-turbo-int8") {
        tokens = dir + "turbo-tokens.txt";
        encoder = dir + "turbo-encoder.int8.onnx";
        decoder = dir + "turbo-decoder.int8.onnx";
        m.whisper.encoder = encoder.c_str();
        m.whisper.decoder = decoder.c_str();
        m.whisper.language = language == "auto" ? "" : language.c_str();
        m.whisper.task = "transcribe";
    } else if (id == "qwen3-asr-0.6b-int8") {
        m.qwen3_asr = {
            conv.c_str(), encoder.c_str(), decoder.c_str(), tokenizer.c_str(), 512, 128, 0, 0.8f, 42, ""};
    } else
        m.sense_voice = {path.c_str(), id == "funasr-nano-int8" ? "auto" : language.c_str(), 1};
    if (id != "qwen3-asr-0.6b-int8")
        m.tokens = tokens.c_str();
    auto recognizer = own(SherpaOnnxCreateOfflineRecognizer(&c), SherpaOnnxDestroyOfflineRecognizer);
    auto extension = live ? str(q, "format") : file.substr(file.find_last_of('.') + 1);
    std::transform(extension.begin(), extension.end(), extension.begin(),
                   [](unsigned char ch) { return std::tolower(ch); });
    int format = extension == "webm" || extension == "mkv" ? KT_AUDIO_WEBM
                 : extension == "flv"                      ? KT_AUDIO_FLV
                 : extension == "ts"                       ? KT_AUDIO_MPEG_TS
                                                           : KT_AUDIO_MP4;
    std::ifstream in;
    std::unique_ptr<InputStream> stream;
    int64_t length = -1;
    if (live)
        stream = std::make_unique<InputStream>(str(q, "session"));
    else if (source.fd >= 0)
        length = source.length;
    else {
        in.open(file, std::ios::binary | std::ios::ate);
        require(in.good(), "Video not saved locally");
        length = in.tellg();
    }
    const bool ranged = str(q,"op") == "watch" || (live && q.value("rangeLength", 0LL) > 0);
    if (live && ranged) length = q.at("rangeLength").get<int64_t>();
    kt_audio_options options{format, -1, !live || ranged, length};
    const int64_t anchor = q.value("anchor", 0LL);
    const int64_t until = q.value("windowEnd", 0LL);
    uint64_t generation = 1;
    if (ranged) require(anchor >= 0 && until > anchor && until <= INT64_MAX / 1000 - 1600,
                        "Invalid time range");
    const bool clip = q.contains("regenerate");
    const int64_t clipFrom = q.value("clipFrom", 0LL);
    const bool shortClip = clip && until - clipFrom <= 8000;
    const bool smooth = !clip && !live && !q.value("fromStream", false) && ranged && anchor % 30000 == 0 && until - anchor <= 30000;
    const bool trimStart = smooth && anchor > 0;
    const bool trimEnd = smooth && until % 30000 == 0 && until / 30000 < q.value("windowCount", 0);
    require(anchor >= 0 && anchor <= INT64_MAX / 1000 && resumeMs >= 0 && resumeMs <= INT64_MAX / 1000,
            "Invalid time range");
    const int64_t seekAt = manual ? std::max<int64_t>(0, resumeMs - SpeechWindows::marginMs) :
                           trimStart ? anchor - SpeechWindows::marginMs : anchor;
    const auto stopAt = trimEnd ? until + SpeechWindows::marginMs : until;
    bool seekPending = (ranged || manual) && seekAt > 0;
    kt_audio *raw = nullptr;
    require(kt_audio_create(&options, &raw) == KT_AUDIO_OK, "Unable to initialize audio");
    auto audio = own(raw, kt_audio_destroy);
    std::array<uint8_t, KT_AUDIO_MAX_READ> bytes;
    std::array<float, KT_AUDIO_MAX_PCM> pcm;
    int64_t origin = 0, base = 0, duration = 0;
    bool sawPcm = false;
    auto progress = [&](int64_t ms) {
        if (manual) job.processedMs = std::max(job.processedMs.load(), ms);
        if (duration > 0) job.percent = int(std::clamp(ms * 99000.0 / duration, 0.0, 99.0));
    };
    auto recognize = [&](const float *samples, int count) -> Transcript {
        job.check();
        auto input = own(SherpaOnnxCreateOfflineStream(recognizer.get()), SherpaOnnxDestroyOfflineStream);
        SherpaOnnxAcceptWaveformOffline(input.get(), 16000, samples, count);
        SherpaOnnxDecodeOfflineStream(recognizer.get(), input.get());
        auto result = own(SherpaOnnxGetOfflineStreamResult(input.get()), SherpaOnnxDestroyOfflineRecognizerResult);
        job.check();
        return {result->text ? result->text : "", result->lang && *result->lang ? result->lang : language};
    };
    auto drain = [&](const Publish &send) {
        while (!SherpaOnnxVoiceActivityDetectorEmpty(vad.get())) {
            job.check();
            auto seg = own(SherpaOnnxVoiceActivityDetectorFront(vad.get()), SherpaOnnxDestroySpeechSegment);
            SherpaOnnxVoiceActivityDetectorPop(vad.get());
            auto [text, detected] = recognize(seg->samples, seg->n);
            if (text.empty()) continue;
            auto start = std::max<int64_t>(0, base + seg->start / 16);
            J row = {{"start", start}, {"end", start + std::max(1, seg->n / 16)}, {"text", text}};
            row["lang"] = detected;
            send(row);
        }
    };
    std::unique_ptr<SpeakerAnalysis> analysis;
    if (session) analysis = std::make_unique<SpeakerAnalysis>(root, *session, job);
    std::unique_ptr<SpeechWindows> windows;
    if (analysis || trimStart || trimEnd || clip) {
        const SpeechCuts cuts{resumeMs, trimStart ? anchor : 0, trimEnd ? until : 0, smooth || shortClip};
        windows = std::make_unique<SpeechWindows>(cuts, [&](const SpeechSlice &slice) {
            job.check();
            job.phase = "recognize";
            std::vector<J> rows;
            // The PCM is immutable until this callback returns. Keep a single
            // detector in flight and join it before separating any voices.
            std::future<std::vector<Voice>> activity;
            // Diarization, CAM++ and separation all index the same PCM,
            // including any non-owned lookaround at the beginning.
            base = slice.begin / 16 + (analysis ? 0 : slice.baseMs);
            const Publish emit = [&](const J &row) { rows.push_back(row); };
            const Publish &send = analysis ? emit : publish;
            if (std::any_of(slice.pcm.begin() + slice.begin, slice.pcm.begin() + slice.end,
                            [](float x) { return x != 0; })) {
                if (analysis && !clip && q.value("pipeline", false) && q.value("overlapOnly", false) &&
                    slice.pcm.size() >= 16000) {
                    try {
                        activity = std::async(std::launch::async, [&] { return analysis->detect(slice); });
                    } catch (const std::system_error &) {
                        // A constrained device can still run the stages in order.
                    }
                }
                if (shortClip) {
                    auto [text, detected] = recognize(slice.pcm.data() + slice.begin, slice.end - slice.begin);
                    if (!text.empty()) send({{"start", base}, {"end", base + (slice.end - slice.begin) / 16},
                                             {"text", text}, {"lang", detected}});
                } else {
                    SherpaOnnxVoiceActivityDetectorReset(vad.get());
                    for (int pos = slice.begin; pos < slice.end; pos += 512) {
                        job.check();
                        SherpaOnnxVoiceActivityDetectorAcceptWaveform(vad.get(), slice.pcm.data() + pos,
                                                                      std::min(512, slice.end - pos));
                        drain(send);
                    }
                    SherpaOnnxVoiceActivityDetectorFlush(vad.get());
                    drain(send);
                }
            }
            if (analysis) analysis->process(slice, std::move(rows), q.value("separate", false),
                                            q.value("overlapOnly", false), recognize, activity);
            progress(slice.throughMs());
            job.phase = "recognize";
        });
    }
    while (true) {
        job.check();
        kt_audio_event event{};
        int result = kt_audio_next(raw, 250, &event, pcm.data(), pcm.size());
        if (result == KT_AUDIO_TIMEOUT)
            continue;
        require(result == KT_AUDIO_OK, "Unable to read audio");
        if (event.generation < generation) continue;
        if (event.kind == KT_AUDIO_READ) {
            if (stream) {
                int count = ranged ? stream->readAt(bytes.data(), event.count, job, event.byte_offset, length)
                                   : stream->read(bytes.data(), event.count, job);
                require(kt_audio_supply(raw, event.generation, event.request,
                                        count ? KT_AUDIO_BYTES : KT_AUDIO_INPUT_EOF,
                                        count ? bytes.data() : nullptr, count) == KT_AUDIO_OK,
                        "Unable to read online audio");
                continue;
            }
            if (source.fd >= 0)
                source.read(bytes.data(), event.byte_offset, event.count);
            else {
                in.clear();
                in.seekg(event.byte_offset);
                in.read(reinterpret_cast<char *>(bytes.data()), event.count);
                require(in.gcount() == event.count, "Unable to read video");
            }
            require(kt_audio_supply(raw, event.generation, event.request, KT_AUDIO_BYTES, bytes.data(),
                                    event.count) == KT_AUDIO_OK,
                    "Unable to read video");
        } else if (event.kind == KT_AUDIO_OPENED) {
            if (seekPending) {
                seekPending = false;
                require(kt_audio_seek(raw, seekAt * 1000, &generation) == KT_AUDIO_OK, "Unable to seek audio");
                continue;
            }
            origin = event.pts_us;
            duration = event.duration_us;
            if (manual) {
                job.totalMs = std::max<int64_t>(0, duration / 1000);
                progress(resumeMs);
            }
        } else if (event.kind == KT_AUDIO_PCM) {
            int64_t relative;
            require(!__builtin_sub_overflow(event.pts_us, origin, &relative), "Invalid video timestamps");
            if (ranged) {
                if (relative >= stopAt * 1000) break;
                if (relative > stopAt * 1000 - 2000000)
                    event.count = std::min<int64_t>(event.count, (stopAt * 1000 - relative) * 16 / 1000);
                if (!event.count) break;
            }
            const int64_t ms = relative / 1000 + (live && !ranged ? anchor : 0);
            if (clip) {
                // HLS timestamps are relative to the first segment of this window.
                // Keep draining the input so the network producer can finish.
                if (ms >= until || ms + (event.count + 15) / 16 <= clipFrom) continue;
                const auto skip = int(std::max<int64_t>(0, clipFrom - ms) * 16);
                const auto stop = int(std::min<int64_t>(event.count, (until - ms) * 16));
                if (stop > skip) windows->append(ms + skip / 16, pcm.data() + skip, stop - skip, event.flags != 0);
                continue;
            }
            if (windows) {
                windows->append(ms, pcm.data(), event.count, event.flags != 0);
                continue;
            }
            if (!sawPcm || event.flags) {
                if (sawPcm) {
                    SherpaOnnxVoiceActivityDetectorFlush(vad.get());
                    drain(publish);
                    SherpaOnnxVoiceActivityDetectorReset(vad.get());
                }
                base = ms;
            }
            sawPcm = true;
            SherpaOnnxVoiceActivityDetectorAcceptWaveform(vad.get(), pcm.data(), event.count);
            drain(publish);
            progress(ms);
        } else if (event.kind == KT_AUDIO_EOF)
            break;
        else
            require(false, "No recognizable audio track", "audio_decode_failed");
    }
    if (windows) windows->finish();
    else {
        SherpaOnnxVoiceActivityDetectorFlush(vad.get());
        drain(publish);
    }
    job.check();
    if (manual) {
        if (job.totalMs > 0) job.processedMs = job.totalMs.load();
        job.percent = 100;
    }
}
} // namespace kt
