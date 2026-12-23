#include "session.hpp"

#include <cerrno>
#include <cstring>
#include <limits>
#include <memory>
#include <mutex>
#include <new>

extern "C" {
#include <libavutil/error.h>
}

bool kt_audio::obsolete(uint64_t id) const {
    return canceled.load() || generation.load() != id;
}

bool kt_audio::publish(uint64_t id, kt_audio_event event, const float *samples) {
    std::unique_lock lock(mutex);
    changed.wait(lock, [&] { return !pending.kind || obsolete(id); });
    if (obsolete(id)) return false;
    event.generation = id;
    pending = event;
    if (samples) std::memcpy(pcm.data(), samples, event.count * sizeof(float));
    changed.notify_all();
    return true;
}

int kt_audio::read(uint64_t id, int64_t offset, uint8_t *output, int limit,
                   Clock::time_point deadline, int &input_status) {
    std::unique_lock lock(mutex);
    if (!changed.wait_until(lock, deadline, [&] { return !pending.kind || obsolete(id); }))
        return AVERROR(ETIMEDOUT);
    if (obsolete(id)) return AVERROR_EXIT;

    pending = {};
    pending.kind = KT_AUDIO_READ;
    pending.generation = id;
    pending.request = ++next_request;
    pending.byte_offset = offset;
    pending.count = limit;
    read_delivered = false;
    read_replied = false;
    changed.notify_all();
    const bool replied = changed.wait_until(lock, deadline, [&] {
        return read_replied || obsolete(id);
    });
    if (obsolete(id)) return AVERROR_EXIT;

    pending = {};
    changed.notify_all();
    if (!replied) return AVERROR(ETIMEDOUT);
    input_status = reply_status;
    switch (reply_status) {
        case KT_AUDIO_BYTES:
            std::memcpy(output, reply_bytes.data(), reply_count);
            return reply_count;
        case KT_AUDIO_INPUT_EOF:
            return AVERROR_EOF;
        case KT_AUDIO_INPUT_DISCONTINUITY:
            return AVERROR_EXIT;
        default:
            return AVERROR(EIO);
    }
}

void kt_audio::run() {
    uint64_t previous = 0;
    while (true) {
        std::unique_lock lock(mutex);
        changed.wait(lock, [&] { return obsolete(previous); });
        if (canceled) return;
        const auto id = generation.load();
        const auto target = position_us;
        lock.unlock();

        int input_status = KT_AUDIO_BYTES;
        int result;
        try {
            result = decode_audio(*this, id, target, input_status);
        } catch (const std::bad_alloc &) {
            result = AVERROR(ENOMEM);
        } catch (...) {
            result = AVERROR_EXTERNAL;
        }
        kt_audio_event terminal{};
        if (input_status == KT_AUDIO_INPUT_DISCONTINUITY) {
            terminal.kind = KT_AUDIO_DISCONTINUITY;
        } else if (result < 0 || input_status == KT_AUDIO_INPUT_FAILED) {
            terminal.kind = KT_AUDIO_FAILED;
            terminal.detail = result < 0 ? result : AVERROR(EIO);
        } else {
            terminal.kind = KT_AUDIO_EOF;
        }
        publish(id, terminal);
        previous = id;
    }
}

int32_t kt_audio_create(const kt_audio_options *options, kt_audio **out) {
    if (!out) return KT_AUDIO_INVALID;
    *out = nullptr;
    if (!options || options->format < KT_AUDIO_MP4 || options->format > KT_AUDIO_MPEG_TS ||
        options->audio_stream < -1 || options->byte_length < -1 ||
        (options->seekable != 0 && options->seekable != 1)) return KT_AUDIO_INVALID;
    try {
        auto session = std::make_unique<kt_audio>(*options);
        session->worker = std::thread([ptr = session.get()] { ptr->run(); });
        *out = session.release();
        return KT_AUDIO_OK;
    } catch (...) {
        return KT_AUDIO_INTERNAL;
    }
}

int32_t kt_audio_next(kt_audio *session, int32_t timeout_ms, kt_audio_event *event,
                      float *pcm, int32_t capacity) {
    if (!session || timeout_ms < 0 || !event || !pcm || capacity < KT_AUDIO_MAX_PCM)
        return KT_AUDIO_INVALID;
    try {
        std::unique_lock lock(session->mutex);
        const bool ready = session->changed.wait_for(lock, std::chrono::milliseconds(timeout_ms), [&] {
            return session->pending.kind &&
                   (session->pending.kind != KT_AUDIO_READ || !session->read_delivered);
        });
        if (!ready) return KT_AUDIO_TIMEOUT;

        *event = session->pending;
        if (event->kind == KT_AUDIO_READ) {
            session->read_delivered = true;
        } else {
            if (event->kind == KT_AUDIO_PCM)
                std::memcpy(pcm, session->pcm.data(), event->count * sizeof(float));
            if (event->kind >= KT_AUDIO_EOF) session->terminal_delivered = true;
            session->pending = {};
            session->changed.notify_all();
        }
        return KT_AUDIO_OK;
    } catch (...) {
        return KT_AUDIO_INTERNAL;
    }
}

int32_t kt_audio_supply(kt_audio *session, uint64_t generation, uint64_t request,
                        int32_t status, const uint8_t *bytes, int32_t count) {
    if (!session || status < KT_AUDIO_BYTES || status > KT_AUDIO_INPUT_FAILED ||
        (status == KT_AUDIO_BYTES ? (!bytes || count <= 0) : count != 0))
        return KT_AUDIO_INVALID;
    try {
        std::lock_guard lock(session->mutex);
        const auto &pending = session->pending;
        if (session->obsolete(generation) || pending.kind != KT_AUDIO_READ ||
            pending.request != request || !session->read_delivered || session->read_replied)
            return KT_AUDIO_STALE;
        if (count > pending.count) return KT_AUDIO_INVALID;

        if (count) std::memcpy(session->reply_bytes.data(), bytes, count);
        session->reply_status = status;
        session->reply_count = count;
        session->read_replied = true;
        session->changed.notify_all();
        return KT_AUDIO_OK;
    } catch (...) {
        return KT_AUDIO_INTERNAL;
    }
}

int32_t kt_audio_seek(kt_audio *session, int64_t position_us, uint64_t *generation) {
    if (!session || !session->options.seekable || position_us < 0 || !generation)
        return KT_AUDIO_INVALID;
    try {
        std::lock_guard lock(session->mutex);
        if (session->canceled) return KT_AUDIO_STALE;
        if (session->generation == std::numeric_limits<uint64_t>::max()) return KT_AUDIO_INTERNAL;

        session->position_us = position_us;
        *generation = ++session->generation;
        session->terminal_delivered = false;
        session->pending = {};
        session->changed.notify_all();
        return KT_AUDIO_OK;
    } catch (...) {
        return KT_AUDIO_INTERNAL;
    }
}

void kt_audio_cancel(kt_audio *session) {
    if (!session) return;
    try {
        std::lock_guard lock(session->mutex);
        if (session->canceled.exchange(true)) return;
        session->pending = {};
        session->pending.generation = session->generation;
        if (!session->terminal_delivered) session->pending.kind = KT_AUDIO_CANCELED;
        session->changed.notify_all();
    } catch (...) {
        std::terminate();
    }
}

void kt_audio_destroy(kt_audio *session) {
    if (!session) return;
    kt_audio_cancel(session);
    try {
        session->worker.join();
        delete session;
    } catch (...) {
        std::terminate();
    }
}
