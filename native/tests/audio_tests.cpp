#include "kotolia_audio.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <fcntl.h>
#include <fstream>
#include <future>
#include <memory>
#include <string>
#include <unistd.h>
#include <vector>

#define CHECK(test) do { if (!(test)) { std::fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #test); std::abort(); } } while (0)

struct TestSession {
    kt_audio *handle = nullptr;
    std::array<float, KT_AUDIO_MAX_PCM> pcm;
    uint64_t generation = 1;

    TestSession(int format, int64_t length) {
        kt_audio_options options{format, -1, length >= 0, length};
        CHECK(kt_audio_create(&options, &handle) == KT_AUDIO_OK);
    }
    ~TestSession() { kt_audio_destroy(handle); }

    kt_audio_event next() {
        kt_audio_event e{};
        CHECK(kt_audio_next(handle, 3000, &e, pcm.data(), pcm.size()) == KT_AUDIO_OK);
        CHECK(e.generation == generation);
        return e;
    }

    void seek(int64_t position) {
        const auto old = generation;
        CHECK(kt_audio_seek(handle, position, &generation) == KT_AUDIO_OK);
        CHECK(generation == old + 1);
    }

    void decode(const std::vector<uint8_t> &data, int64_t position, bool success = true) {
        int64_t frames = 0, first = 0, origin = 0;
        float peak = 0;
        bool opened = false;
        for (int i = 0; i < 10000; ++i) {
            const auto e = next();
            if (e.kind == KT_AUDIO_READ) {
                CHECK(e.byte_offset >= 0 && e.byte_offset <= int64_t(data.size()));
                const auto count = std::min<int64_t>({e.count, 723, int64_t(data.size()) - e.byte_offset});
                CHECK(kt_audio_supply(handle, generation, e.request,
                      count ? KT_AUDIO_BYTES : KT_AUDIO_INPUT_EOF,
                      data.data() + e.byte_offset, count) == KT_AUDIO_OK);
            } else if (e.kind == KT_AUDIO_OPENED) {
                CHECK(!opened);
                opened = true;
                origin = e.pts_us;
            } else if (e.kind == KT_AUDIO_PCM) {
                CHECK(opened && e.count > 0 && e.first_frame == frames);
                if (!frames) {
                    first = e.pts_us;
                    if (generation > 1) {
                        CHECK(e.flags & KT_AUDIO_PCM_DISCONTINUOUS);
                        CHECK(first >= origin + position && first < origin + position + 2000);
                    }
                }
                CHECK(std::abs(e.pts_us - first - frames * 1000000 / KT_AUDIO_RATE) <= 1);
                frames += e.count;
                for (int n = 0; n < e.count; ++n) {
                    CHECK(std::isfinite(pcm[n]));
                    peak = std::max(peak, std::abs(pcm[n]));
                }
            } else if (success) {
                std::printf("gen=%llu first=%lld frames=%lld peak=%.3f status=%d error=%d\n",
                     (unsigned long long)generation, (long long)first, (long long)frames, peak, e.kind, e.detail);
                CHECK(e.kind == KT_AUDIO_EOF && peak > 0.06f);
                CHECK(std::abs(frames - (3000000 - position) * KT_AUDIO_RATE / 1000000) < 1100);
                return;
            } else {
                CHECK(e.kind == KT_AUDIO_FAILED && e.detail < 0);
                return;
            }
        }
        CHECK(false);
    }
};

std::vector<uint8_t> load(const std::string &path) {
    std::ifstream file(path, std::ios::binary);
    CHECK(file.good());
    return {std::istreambuf_iterator<char>(file), {}};
}

// Supply just the first two thirds of a low-bitrate 15s stream. The reader
// must yield audio without waiting for EOF or a new live segment.
static void check_live_audio_start(const std::vector<uint8_t> &data) {
    TestSession session(KT_AUDIO_MPEG_TS, -1);
    const auto limit = int64_t(data.size()) * 2 / 3;
    int64_t position = 0;
    while (true) {
        const auto event = session.next();
        if (event.kind == KT_AUDIO_OPENED) continue;
        if (event.kind == KT_AUDIO_PCM) {
            CHECK(event.first_frame == 0 && event.count > 0);
            std::printf("Live TS first audio after %lld bytes\n", (long long)position);
            return;
        }
        CHECK(event.kind == KT_AUDIO_READ && event.byte_offset == position);
        const auto count = std::min<int64_t>(event.count, limit - position);
        CHECK(count > 0);
        CHECK(kt_audio_supply(session.handle, session.generation, event.request, KT_AUDIO_BYTES,
                              data.data() + position, int(count)) == KT_AUDIO_OK);
        position += count;
    }
}

void check_subtitles();
void check_schedule(const std::string &path);

int main(int argc, char **argv) {
    CHECK(argc == 2);
    setbuf(stdout, nullptr);
    check_subtitles();
    check_schedule(std::string(argv[1]) + "/caption-scheduling.json");
    const std::string dir = std::string(argv[1]) + "/";
    check_live_audio_start(load(dir + "live-tone.ts"));
    for (auto [file, format] : {std::pair{"tone.mp4", KT_AUDIO_MP4}, {"clip.mp4", KT_AUDIO_MP4},
         {"tone.webm", KT_AUDIO_WEBM}, {"tone.flv", KT_AUDIO_FLV},
         {"tone.ts", KT_AUDIO_MPEG_TS}, {"late-audio.ts", KT_AUDIO_MPEG_TS}, {"fragmented.mp4", KT_AUDIO_MP4}}) {
        std::puts(file);
        const auto data = load(dir + file);
        const bool seekable = format == KT_AUDIO_WEBM ||
            (format == KT_AUDIO_MP4 && std::string(file) != "fragmented.mp4");
        TestSession session(format, seekable ? int64_t(data.size()) : -1);
        session.decode(data, 0);
        if (seekable) {
            session.seek(1234567);
            session.decode(data, 1234567);
            session.seek(0);
            const auto stale = session.next();
            CHECK(stale.kind == KT_AUDIO_READ);
            session.seek(500000);
            CHECK(kt_audio_supply(session.handle, stale.generation, stale.request,
                  KT_AUDIO_INPUT_FAILED, nullptr, 0) == KT_AUDIO_STALE);
            session.decode(data, 500000);
        } else {
            CHECK(kt_audio_seek(session.handle, 0, &session.generation) == KT_AUDIO_INVALID);
        }
    }
    for (const auto &data : {load(dir + "silent.mp4"), std::vector<uint8_t>(1000, 0xff)}) {
        TestSession(KT_AUDIO_MP4, data.size()).decode(data, 0, false);
    }
    {
        TestSession session(KT_AUDIO_MP4, -1);
        CHECK(session.next().kind == KT_AUDIO_READ);
        auto reader = std::async(std::launch::async, [&]{ return session.next(); });
        kt_audio_cancel(session.handle);
        CHECK(reader.get().kind == KT_AUDIO_CANCELED);
        kt_audio_cancel(session.handle);
    }
    {
        TestSession session(KT_AUDIO_FLV, -1);
        auto e = session.next();
        CHECK(kt_audio_supply(session.handle, 1, e.request, KT_AUDIO_INPUT_DISCONTINUITY,
                              nullptr, 0) == KT_AUDIO_OK);
        CHECK(session.next().kind == KT_AUDIO_DISCONTINUITY);
    }
    int fd = open((dir + "clip.mp4").c_str(), O_RDONLY);
    CHECK(fd >= 0);
    const auto size = lseek(fd, 0, SEEK_END);
    float peaks[512];
    CHECK(kt_audio_waveform(fd, 0, size, KT_AUDIO_MP4, peaks, 512, nullptr, nullptr) == KT_AUDIO_EOF);
    CHECK(*std::max_element(peaks, peaks + 512) > .06f);
    CHECK(lseek(fd, 0, SEEK_CUR) == size);
    CHECK(kt_audio_waveform(fd, 0, size, KT_AUDIO_MP4, peaks, 512, [](void*) { return 1; },
                            nullptr) == KT_AUDIO_CANCELED);
    close(fd);
    std::puts("PASS");
}
