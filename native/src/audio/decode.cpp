#include "session.hpp"

#include <algorithm>
#include <cerrno>
#include <cstdio>
#include <limits>

extern "C" {
#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/common.h>
#include <libavutil/mathematics.h>
#include <libswresample/swresample.h>
}

namespace {
constexpr AVRational microseconds{1, AV_TIME_BASE};
constexpr AVRational samples{1, KT_AUDIO_RATE};
constexpr int64_t seek_preroll_us = 150000;
constexpr int64_t timestamp_gap_us = 100000;
constexpr int avio_size = 8192;

struct Input {
    kt_audio &session;
    uint64_t generation;
    int &status;
    kt_audio::Clock::time_point deadline = kt_audio::Clock::now() + std::chrono::seconds(10);
    int64_t cursor = 0;
    int error = 0;

    static int interrupt(void *opaque) {
        const auto &io = *static_cast<Input *>(opaque);
        return io.session.obsolete(io.generation) || io.error ||
               kt_audio::Clock::now() >= io.deadline;
    }

    static int read(void *opaque, uint8_t *out, int limit) {
        auto &io = *static_cast<Input *>(opaque);
        if (io.error) return io.error;
        if (io.session.obsolete(io.generation)) return AVERROR_EXIT;
        if (kt_audio::Clock::now() >= io.deadline) return io.error = AVERROR(ETIMEDOUT);
        const auto length = io.session.options.byte_length;
        if (length == io.cursor) return AVERROR_EOF;
        const auto remaining = (length < 0 ? INT64_MAX : length) - io.cursor;
        if (remaining <= 0) return io.error = AVERROR(EOVERFLOW);

        const int bounded = static_cast<int>(std::min<int64_t>({limit, KT_AUDIO_MAX_READ, remaining}));
        const int count = io.session.read(io.generation, io.cursor, out, bounded, io.deadline,
                                          io.status);
        if (count > 0) {
            io.cursor += count;
            return count;
        }
        if (count != AVERROR_EOF) return io.error = count;
        if (length >= 0) return io.error = AVERROR(EIO); // EOF before declared length.
        return count;
    }

    static int64_t seek(void *opaque, int64_t offset, int whence) {
        auto &io = *static_cast<Input *>(opaque);
        if (interrupt(&io)) return AVERROR_EXIT;
        const auto length = io.session.options.byte_length;
        whence &= ~AVSEEK_FORCE;
        if (whence == AVSEEK_SIZE) return length < 0 ? AVERROR(ENOSYS) : length;
        if (!io.session.options.seekable) return AVERROR(ENOSYS);
        int64_t base = 0;
        if (whence == SEEK_CUR) base = io.cursor;
        else if (whence == SEEK_END && length >= 0) base = length;
        else if (whence != SEEK_SET) return AVERROR(EINVAL);
        if (offset < -base || offset > (length < 0 ? INT64_MAX : length) - base)
            return AVERROR(EINVAL);
        io.cursor = base + offset;
        return io.cursor;
    }

    static int deny_external(AVFormatContext *, AVIOContext **, const char *, int, AVDictionary **) {
        return AVERROR(EPERM);
    }
};

struct Demuxer {
    AVFormatContext *format = nullptr;
    AVIOContext *io = nullptr;

    ~Demuxer() {
        avformat_close_input(&format);
        if (io) {
            av_freep(&io->buffer);
            avio_context_free(&io);
        }
    }

    int open(Input &input, const char *name) {
        const auto *demuxer = av_find_input_format(name);
        if (!demuxer) return AVERROR_DEMUXER_NOT_FOUND;
        format = avformat_alloc_context();
        if (!format) return AVERROR(ENOMEM);

        auto *buffer = static_cast<uint8_t *>(av_malloc(avio_size));
        if (!buffer) return AVERROR(ENOMEM);
        io = avio_alloc_context(buffer, avio_size, 0, &input, Input::read, nullptr, Input::seek);
        if (!io) {
            av_free(buffer);
            return AVERROR(ENOMEM);
        }
        io->seekable = input.session.options.seekable ? AVIO_SEEKABLE_NORMAL : 0;
        format->pb = io;
        format->flags |= AVFMT_FLAG_CUSTOM_IO;
        format->io_open = Input::deny_external;
        format->interrupt_callback = {Input::interrupt, &input};
        // A TS window can start with a video-only bumper or a late PMT.
        // Keep a bounded probe and the same interrupt deadline for missing audio.
        const bool transport = input.session.options.format == KT_AUDIO_MPEG_TS;
        format->probesize = transport ? 3 * 1024 * 1024 : input.session.options.seekable ? 512 * 1024 : 128 * 1024;
        format->max_analyze_duration = transport ? 5000000 : 450000;
        // AAC in a low-bitrate live TS can take minutes to fill a 512-packet
        // codec probe. Limit that per-stream wait, keeping the wider PMT scan.
        format->max_probe_packets = transport ? (input.session.options.seekable ? 512 : 16) : 96;
        format->fps_probe_size = 0;
        format->max_streams = 32;

        AVDictionary *options = nullptr;
        if (transport) av_dict_set(&options, "scan_all_pmts", "1", 0);
        const int status = avformat_open_input(&format, nullptr, demuxer, &options);
        av_dict_free(&options);
        if (status < 0) return status;
        return avformat_find_stream_info(format, nullptr);
    }
};

struct Codec {
    AVCodecContext *context = nullptr;
    AVPacket *packet = nullptr;
    AVFrame *frame = nullptr;

    ~Codec() {
        av_frame_free(&frame);
        av_packet_free(&packet);
        avcodec_free_context(&context);
    }

    int open(const AVCodec *decoder, const AVStream &stream) {
        context = avcodec_alloc_context3(decoder);
        packet = av_packet_alloc();
        frame = av_frame_alloc();
        if (!context || !packet || !frame) return AVERROR(ENOMEM);
        const int status = avcodec_parameters_to_context(context, stream.codecpar);
        if (status < 0) return status;
        context->pkt_timebase = stream.time_base;
        context->thread_count = 1;
        return avcodec_open2(context, decoder, nullptr);
    }
};

struct Resampler {
    kt_audio &session;
    uint64_t generation;
    int64_t floor;
    bool discontinuity;
    SwrContext *context = nullptr;
    AVChannelLayout layout{};
    int rate = 0;
    int format = 0;
    int64_t anchor_us = AV_NOPTS_VALUE;
    int64_t segment_frames = 0;
    int64_t delivered_frames = 0;
    std::array<float, KT_AUDIO_MAX_PCM> pcm{};

    ~Resampler() {
        swr_free(&context);
        av_channel_layout_uninit(&layout);
    }

    int64_t next_pts() const {
        return av_sat_add64(anchor_us, av_rescale_q(segment_frames, samples, microseconds));
    }

    int emit(int count) {
        if (count <= 0) return count;
        const auto pts = next_pts();
        if (segment_frames > INT64_MAX - count) return AVERROR(EOVERFLOW);
        segment_frames += count;
        int64_t skip = 0;
        if (pts < floor) {
            if (next_pts() <= floor) return 0;
            // Round up to the first sample whose timestamp reaches the seek target.
            skip = av_rescale_rnd(av_sat_sub64(floor, pts), KT_AUDIO_RATE, AV_TIME_BASE, AV_ROUND_UP);
            if (skip >= count) return 0;
        }
        kt_audio_event event{};
        event.kind = KT_AUDIO_PCM;
        event.count = count - static_cast<int>(skip);
        event.flags = discontinuity ? KT_AUDIO_PCM_DISCONTINUOUS : 0;
        event.pts_us = av_sat_add64(anchor_us,
            av_rescale_q(segment_frames - count + skip, samples, microseconds));
        // Integer rounding at half-microseconds can differ at different anchors.
        if (event.pts_us < floor) {
            ++skip;
            if (!--event.count) return 0;
            event.pts_us = av_sat_add64(anchor_us,
                av_rescale_q(segment_frames - count + skip, samples, microseconds));
        }
        event.first_frame = delivered_frames;
        if (delivered_frames > INT64_MAX - event.count) return AVERROR(EOVERFLOW);
        if (!session.publish(generation, event, pcm.data() + skip)) return AVERROR_EXIT;
        delivered_frames += event.count;
        discontinuity = false;
        return 0;
    }

    int drain() {
        if (!context) return 0;
        uint8_t *out[] = {reinterpret_cast<uint8_t *>(pcm.data())};
        while (!session.obsolete(generation)) {
            const int count = swr_convert(context, out, static_cast<int>(pcm.size()), nullptr, 0);
            if (count <= 0) return count;
            const int status = emit(count);
            if (status < 0) return status;
        }
        return AVERROR_EXIT;
    }

    int convert(const AVFrame &frame, AVRational base) {
        if (frame.sample_rate <= 0 || frame.nb_samples <= 0 ||
            !av_channel_layout_check(&frame.ch_layout)) return AVERROR_INVALIDDATA;
        auto pts = frame.best_effort_timestamp;
        if (pts != AV_NOPTS_VALUE) pts = av_rescale_q(pts, base, microseconds);
        if (pts == AV_NOPTS_VALUE && !context) return 0;

        if (context) {
            const bool changed = rate != frame.sample_rate || format != frame.format ||
                                 av_channel_layout_compare(&layout, &frame.ch_layout) != 0;
            const int64_t expected = av_sat_add64(next_pts(), swr_get_delay(context, AV_TIME_BASE));
            const int64_t delta = pts == AV_NOPTS_VALUE ? 0 : av_sat_sub64(pts, expected);
            if (changed || delta < -timestamp_gap_us || delta > timestamp_gap_us) {
                const int status = drain();
                if (status < 0) return status;
                if (pts == AV_NOPTS_VALUE) pts = next_pts();
                swr_free(&context);
                av_channel_layout_uninit(&layout);
                discontinuity = true;
            }
        }
        if (!context) {
            int status = av_channel_layout_copy(&layout, &frame.ch_layout);
            if (status < 0) return status;
            rate = frame.sample_rate;
            format = frame.format;
            const AVChannelLayout mono = AV_CHANNEL_LAYOUT_MONO;
            status = swr_alloc_set_opts2(&context, &mono, AV_SAMPLE_FMT_FLT, KT_AUDIO_RATE,
                                         &layout, static_cast<AVSampleFormat>(format), rate, 0, nullptr);
            if (status < 0) return status;
            status = swr_init(context);
            if (status < 0) return status;
            anchor_us = pts;
            segment_frames = 0;
        }
        const int bound = swr_get_out_samples(context, frame.nb_samples);
        if (bound < 0) return bound;
        if (bound > static_cast<int>(pcm.size())) return AVERROR(EOVERFLOW);
        uint8_t *out[] = {reinterpret_cast<uint8_t *>(pcm.data())};
        return emit(swr_convert(context, out, static_cast<int>(pcm.size()),
                    const_cast<const uint8_t **>(frame.extended_data), frame.nb_samples));
    }
};

int decode_packets(Input &input, AVFormatContext &format, Codec &codec, int stream,
                   Resampler &resampler) {
    bool draining = false;
    while (!Input::interrupt(&input)) {
        int status = avcodec_receive_frame(codec.context, codec.frame);
        if (status == AVERROR_EOF) return resampler.drain();
        if (status >= 0) {
            status = resampler.convert(*codec.frame, format.streams[stream]->time_base);
            av_frame_unref(codec.frame);
        } else if (status == AVERROR(EAGAIN) && !draining) {
            status = av_read_frame(&format, codec.packet);
            if (input.error) return input.error;
            if (status == AVERROR_EOF) {
                draining = true;
                status = avcodec_send_packet(codec.context, nullptr);
            } else if (status >= 0) {
                if (codec.packet->stream_index == stream)
                    status = avcodec_send_packet(codec.context, codec.packet);
                av_packet_unref(codec.packet);
            }
        }
        if (status < 0) return status;
    }
    return input.error ? input.error : AVERROR_EXIT;
}
} // namespace

int decode_audio(kt_audio &session, uint64_t generation, int64_t position_us,
                 int &input_status) {
    static constexpr const char *formats[] = {"mov", "matroska", "flv", "mpegts"};
    Input input{session, generation, input_status};
    Demuxer demuxer;
    int status = demuxer.open(input, formats[session.options.format]);
    if (input.error) return input.error;
    if (status < 0) return status;
    if (Input::interrupt(&input)) return AVERROR_EXIT;

    auto &format = *demuxer.format;
    const AVCodec *decoder = nullptr;
    const int requested = session.options.audio_stream;
    if (requested >= 0 && (static_cast<unsigned>(requested) >= format.nb_streams ||
        format.streams[requested]->codecpar->codec_type != AVMEDIA_TYPE_AUDIO))
        return AVERROR_STREAM_NOT_FOUND;

    const int stream = av_find_best_stream(&format, AVMEDIA_TYPE_AUDIO, requested, -1, &decoder, 0);
    if (stream < 0) return stream;
    Codec codec;
    status = codec.open(decoder, *format.streams[stream]);
    if (status < 0) return status;

    const int64_t origin = format.start_time == AV_NOPTS_VALUE ? 0 : format.start_time;
    int64_t floor = INT64_MIN;
    if (generation > 1) {
        if (origin > INT64_MAX - position_us) return AVERROR(EOVERFLOW);
        floor = origin + position_us;
        if (position_us > 0) {
            const auto target = av_sat_sub64(floor, std::min(position_us, seek_preroll_us));
            status = av_seek_frame(&format, -1, target, AVSEEK_FLAG_BACKWARD);
            if (input.error) return input.error;
            if (status < 0) return status;
            if (Input::interrupt(&input)) return AVERROR_EXIT;
            avcodec_flush_buffers(codec.context);
        }
    }
    input.deadline = kt_audio::Clock::time_point::max();

    kt_audio_event opened{};
    opened.kind = KT_AUDIO_OPENED;
    opened.audio_stream = stream;
    opened.pts_us = origin;
    opened.duration_us = format.duration == AV_NOPTS_VALUE ? -1 : format.duration;
    if (!session.publish(generation, opened)) return AVERROR_EXIT;

    Resampler resampler{session, generation, floor, generation > 1};
    status = decode_packets(input, format, codec, stream, resampler);
    if (status == 0 && resampler.anchor_us == AV_NOPTS_VALUE && generation == 1)
        return AVERROR_INVALIDDATA;
    return status;
}
