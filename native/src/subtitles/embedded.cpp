#include "text_tracks.hpp"
#include "media/input.hpp"
#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <unistd.h>
extern "C" {
#include <libavformat/avformat.h>
#include <libavcodec/avcodec.h>
#include <libavutil/base64.h>
}

namespace kt {
namespace {
// Never let a container open other files or take ownership of a picker descriptor.
struct Reader {
    MediaInput input;
    int64_t cursor = 0;
    FILE *file = nullptr;
    AVFormatContext *format = nullptr;
    AVIOContext *io = nullptr;
    AVPacket *packet = nullptr;
    const std::chrono::steady_clock::time_point deadline =
        std::chrono::steady_clock::now() + std::chrono::seconds(12);

    ~Reader() {
        av_packet_free(&packet);
        avformat_close_input(&format);
        if (io) av_freep(&io->buffer);
        avio_context_free(&io);
        if (file) fclose(file);
    }
    static int interrupt(void *opaque) {
        return std::chrono::steady_clock::now() >= static_cast<Reader *>(opaque)->deadline;
    }
    static int read(void *opaque, uint8_t *data, int count) {
        auto &r = *static_cast<Reader *>(opaque);
        if (interrupt(opaque)) return AVERROR_EXIT;
        if (r.cursor >= r.input.length) return AVERROR_EOF;
        count = int(std::min<int64_t>(count, r.input.length - r.cursor));
        try { r.input.read(data, r.cursor, count); }
        catch (...) { return AVERROR(EIO); }
        r.cursor += count;
        return count;
    }
    static int64_t seek(void *opaque, int64_t delta, int whence) {
        auto &r = *static_cast<Reader *>(opaque);
        whence &= ~AVSEEK_FORCE;
        if (whence == AVSEEK_SIZE) return r.input.length;
        auto base = whence == SEEK_CUR ? r.cursor : whence == SEEK_END ? r.input.length : 0;
        if (delta < -base || delta > r.input.length - base) return AVERROR(EINVAL);
        return r.cursor = base + delta;
    }
    bool open(const string &path) {
        if (input.fd < 0) {
            file = fopen(path.c_str(), "rb");
            if (!file || fseeko(file, 0, SEEK_END)) return false;
            input = {fileno(file), 0, ftello(file)};
        }
        if (input.length <= 0) return false;
        auto *buffer = static_cast<uint8_t *>(av_malloc(65536));
        if (!buffer) return false;
        io = avio_alloc_context(buffer, 65536, 0, this, read, nullptr, seek);
        if (!io) { av_free(buffer); return false; }
        format = avformat_alloc_context();
        packet = av_packet_alloc();
        if (!format || !packet) return false;
        format->pb = io;
        format->flags |= AVFMT_FLAG_CUSTOM_IO;
        format->io_open = [](AVFormatContext *, AVIOContext **, const char *, int, AVDictionary **) {
            return AVERROR(EPERM);
        };
        format->interrupt_callback = {interrupt, this};
        format->max_streams = 128;
        format->format_whitelist = av_strdup("mov,mp4,m4a,3gp,3g2,mj2,matroska,webm");
        return avformat_open_input(&format, nullptr, nullptr, nullptr) >= 0;
    }
};

string decode(const AVPacket &packet, AVCodecID codec) {
    if (!packet.data || packet.size <= 0 || packet.size > 65536) return {};
    const auto *p = packet.data;
    int n = packet.size;
    if (codec == AV_CODEC_ID_MOV_TEXT) {
        if (n < 2) return {};
        n = p[0] * 256 + p[1];
        if (n > packet.size - 2) return {};
        p += 2;
    }
    string text(reinterpret_cast<const char *>(p), n);
    if (codec == AV_CODEC_ID_ASS || codec == AV_CODEC_ID_SSA) {
        size_t pos = 0;
        for (int i = 0; i < 8; ++i) {
            pos = text.find(',', pos);
            if (pos == string::npos) return {};
            ++pos;
        }
        text.erase(0, pos);
        if (text.find("{\\p1") != string::npos) return {};
    }
    string out;
    for (size_t i = 0; i < text.size(); ++i) {
        if (text[i] == '{' && text[i+1] == '\\') {
            auto end = text.find('}', i);
            if (end != string::npos) { i = end; continue; }
        }
        if (text[i] == '\\' && (text[i+1] == 'N' || text[i+1] == 'n')) { out += '\n'; ++i; }
        else if (text[i] != '\r' && text[i]) out += text[i];
    }
    return out;
}

// Bitmap subtitles are a display track only. Do not synthesize text or send
// the bitmap to inference. Encode cropped rectangles for native image views.
struct Pictures {
    AVCodecContext *decoder = nullptr;
    J rows = J::array();
    size_t bytes = 0;
    ~Pictures() { avcodec_free_context(&decoder); }

    bool open(AVStream *stream) {
        auto *codec = avcodec_find_decoder(stream->codecpar->codec_id);
        if (!codec || !(decoder = avcodec_alloc_context3(codec))) return false;
        decoder->pkt_timebase = stream->time_base;
        return avcodec_parameters_to_context(decoder, stream->codecpar) >= 0 &&
               avcodec_open2(decoder, codec, nullptr) >= 0;
    }

    string png(const AVSubtitleRect &rect) {
        struct Image {
            AVFrame *frame = av_frame_alloc();
            AVPacket *packet = av_packet_alloc();
            AVCodecContext *ctx = avcodec_alloc_context3(avcodec_find_encoder(AV_CODEC_ID_PNG));
            ~Image() { av_frame_free(&frame); av_packet_free(&packet); avcodec_free_context(&ctx); }
        } image;
        auto *f = image.frame;
        auto *c = image.ctx;
        if (!f || !c || !image.packet || rect.w < 1 || rect.h < 1 || rect.w > 4096 || rect.h > 2160 ||
            !rect.data[0] || !rect.data[1] || rect.linesize[0] < rect.w) return {};
        f->format = c->pix_fmt = AV_PIX_FMT_RGBA;
        f->width = c->width = rect.w;
        f->height = c->height = rect.h;
        c->time_base = {1, 1000};
        c->thread_count = 1;
        if (avcodec_open2(c, avcodec_find_encoder(AV_CODEC_ID_PNG), nullptr) < 0 || av_frame_get_buffer(f, 0) < 0) return {};
        for (int y = 0; y < rect.h; ++y) {
            auto *out = f->data[0] + y * f->linesize[0];
            for (int x = 0; x < rect.w; ++x) {
                auto index = rect.data[0][y * rect.linesize[0] + x];
                uint32_t color = 0;
                if (index < rect.nb_colors) memcpy(&color, rect.data[1] + index * 4, 4);
                *out++ = color >> 16;
                *out++ = color >> 8;
                *out++ = color;
                *out++ = color >> 24;
            }
        }
        if (avcodec_send_frame(c, f) < 0 || avcodec_receive_packet(c, image.packet) < 0) return {};
        auto *packet = image.packet;
        string data(AV_BASE64_SIZE(packet->size), 0);
        if (!av_base64_encode(data.data(), int(data.size()), packet->data, packet->size)) return {};
        data.resize(strlen(data.c_str()));
        return data;
    }

    void append(AVPacket &packet, int64_t at, int64_t duration) {
        struct Frame {
            AVSubtitle sub{};
            ~Frame() { avsubtitle_free(&sub); }
        } frame;
        int got = 0;
        auto &sub = frame.sub;
        if (avcodec_decode_subtitle2(decoder, &sub, &got, &packet) < 0 || !got) return;
        const auto start = at + sub.start_display_time;
        if (!rows.empty() && rows.back()["end"] > start) rows.back()["end"] = start;
        if (!sub.num_rects) return;
        auto end = sub.end_display_time > sub.start_display_time && sub.end_display_time < 86400000
            ? at + sub.end_display_time : start + (duration > 0 ? duration : 10000);
        J images = J::array();
        for (unsigned i = 0; i < sub.num_rects; ++i) {
            const auto &rect = *sub.rects[i];
            if (rect.type != SUBTITLE_BITMAP) continue;
            auto encoded = png(rect);
            if (encoded.empty()) continue;
            if ((bytes += encoded.size()) > 32 * 1024 * 1024) throw std::runtime_error("Subtitle file is too large");
            images.push_back({{"png",std::move(encoded)}, {"x",rect.x}, {"y",rect.y}, {"w",rect.w}, {"h",rect.h}});
        }
        if (!images.empty()) rows.push_back({{"start",start},{"end",end},{"images",std::move(images)},
            {"width",decoder->width},{"height",decoder->height}});
    }
};
} // namespace

J embedded_text(const string &path, MediaInput input, const J &q) {
    Reader r{input};
    if (!r.open(path)) return {};
    J tracks = J::array();
    const auto selected = q.value("index", -1);
    AVStream *stream = nullptr;
    bool picture = false;
    string lang;
    for (unsigned i = 0; i < r.format->nb_streams; ++i) {
        auto *s = r.format->streams[i];
        auto codec = s->codecpar->codec_id;
        bool bitmap = codec == AV_CODEC_ID_HDMV_PGS_SUBTITLE || codec == AV_CODEC_ID_DVD_SUBTITLE ||
                      codec == AV_CODEC_ID_DVB_SUBTITLE;
        if (!bitmap && codec != AV_CODEC_ID_MOV_TEXT && codec != AV_CODEC_ID_SUBRIP && codec != AV_CODEC_ID_ASS &&
            codec != AV_CODEC_ID_SSA && codec != AV_CODEC_ID_WEBVTT && codec != AV_CODEC_ID_TEXT) continue;
        auto *tag = av_dict_get(s->metadata, "language", nullptr, 0);
        auto language = track_language(tag ? tag->value : "");
        tracks.push_back({{"index",i},{"language",language},{"picture",int(bitmap)},
                          {"forced",int(bool(s->disposition & AV_DISPOSITION_FORCED))},
                          {"default",int(bool(s->disposition & AV_DISPOSITION_DEFAULT))}});
        if (int(i) == selected) { stream = s; picture = bitmap; lang = language; }
    }
    if (selected < 0) return {{"tracks",tracks}};
    if (!stream) return {};
    for (unsigned i = 0; i < r.format->nb_streams; ++i)
        if (int(i) != selected) r.format->streams[i]->discard = AVDISCARD_ALL;
    Pictures pictures;
    if (picture && !pictures.open(stream)) return {};
    size_t bytes = 0;
    J rows = J::array();
    auto &p = *r.packet;
    for (;;) {
        if (Reader::interrupt(&r)) return {};
        av_packet_unref(&p);
        int result = av_read_frame(r.format, &p);
        if (result == AVERROR_EOF) break;
        if (result < 0) return {};
        if (p.stream_index != selected || p.pts == AV_NOPTS_VALUE) continue;
        auto at = av_rescale_q(p.pts, stream->time_base, AVRational{1,1000});
        auto duration = av_rescale_q(p.duration, stream->time_base, AVRational{1,1000});
        if (at < -86400000 || at > 86400000 || duration > 86400000) continue;
        if (picture) { pictures.append(p, at, duration); continue; }
        if (duration <= 0 || at + duration <= 0) continue;
        auto text = decode(p, stream->codecpar->codec_id);
        if (text.find_first_not_of(" \n\t") == string::npos) continue;
        if ((bytes += text.size()) > 8 * 1024 * 1024 || rows.size() >= 50000) return {};
        rows.push_back({{"start", std::max<int64_t>(0,at)}, {"end",at+duration},
                        {"lang",lang.empty() ? "" : "track:"+lang}, {"text",text}});
    }
    if (picture) return {{"pictures",std::move(pictures.rows)}};
    (void)rows.dump();
    return {{"rows",std::move(rows)}};
}
} // namespace kt
