#include "kotolia_core.h"

#include <cstddef>
#include <cstdlib>
#include <cstring>

namespace {

constexpr const char *kNotReady =
    "{\"errorCode\":\"not_ready\",\"error\":\"Native core is not available on this build\","
    "\"userError\":false}";

char *CopyResult(const char *text) {
    const size_t size = std::strlen(text) + 1;
    char *result = static_cast<char *>(std::malloc(size));
    if (result != nullptr) {
        std::memcpy(result, text, size);
    }
    return result;
}

} // namespace

extern "C" {

char *kt_call(const char *app_support, const char *request) {
    (void)app_support;
    (void)request;
    return CopyResult(kNotReady);
}

char *kt_call_media(const char *app_support, const char *request, int fd,
                    int64_t offset, int64_t length) {
    (void)app_support;
    (void)request;
    (void)fd;
    (void)offset;
    (void)length;
    return CopyResult(kNotReady);
}

void kt_free(char *result) {
    std::free(result);
}

int kt_stream_push(const char *session, const unsigned char *bytes, int count) {
    (void)session;
    (void)bytes;
    (void)count;
    return -1;
}

}

int kt_audio_waveform(int fd, int64_t offset, int64_t length, int format,
                      float *peaks, size_t peakCount, int (*canceled)(void *),
                      void *context) {
    (void)fd;
    (void)offset;
    (void)length;
    (void)format;
    (void)peaks;
    (void)peakCount;
    (void)canceled;
    (void)context;
    return -1;
}
