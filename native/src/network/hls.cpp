#include <map>
#include "hls.hpp"
#include "job.hpp"
#include "hls_cipher.hpp"
#include <fstream>
#include <sstream>
#include <cstdio>
#include <iomanip>
#include <vector>
#include <cstring>
extern "C" {
#include <libavformat/avformat.h>
}

namespace kt {
namespace {
string attr(const string &line, const string &name) {
    auto marker = line.find(name + "=");
    if (marker == string::npos)
        return "";
    auto begin = marker + name.size() + 1;
    if (begin >= line.size())
        return "";
    if (line[begin] == '"')
        return line.substr(begin + 1, line.find('"', begin + 1) - begin - 1);
    return line.substr(begin, line.find(',', begin) - begin);
}

struct LocalIO {
    FILE *file = nullptr;
    AVIOContext *ctx = nullptr;
    ~LocalIO() {
        if (ctx)
            av_freep(&ctx->buffer);
        avio_context_free(&ctx);
        if (file)
            fclose(file);
    }
    static int read(void *p, uint8_t *bytes, int n) {
        auto f = static_cast<FILE *>(p);
        int count = int(fread(bytes, 1, n, f));
        return count ? count : ferror(f) ? AVERROR(EIO) : AVERROR_EOF;
    }
    static int write(void *p, const uint8_t *bytes, int n) {
        return fwrite(bytes, 1, n, static_cast<FILE *>(p)) == size_t(n) ? n : AVERROR(EIO);
    }
    static int64_t seek(void *p, int64_t offset, int whence) {
        auto f = static_cast<FILE *>(p);
        whence &= ~AVSEEK_FORCE;
        if (whence == AVSEEK_SIZE) {
            auto pos = ftello(f);
            fseeko(f, 0, SEEK_END);
            auto size = ftello(f);
            fseeko(f, pos, SEEK_SET);
            return size;
        }
        return fseeko(f, offset, whence) == 0 ? ftello(f) : AVERROR(EIO);
    }
    void open(const string &path, bool output) {
        file = fopen(path.c_str(), output ? "wb" : "rb");
        require(file, "Unable to read downloaded segment");
        auto *buf = static_cast<uint8_t *>(av_malloc(32768));
        require(buf, "Not enough memory");
        ctx = avio_alloc_context(buf, 32768, output, file, output ? nullptr : read, output ? write : nullptr,
                                 seek);
        if (!ctx)
            av_free(buf);
        require(ctx, "Unable to merge video");
    }
};
struct Input {
    LocalIO source;
    AVFormatContext *in = nullptr;
    AVPacket *pkt = nullptr;
    std::vector<int> mapping;
    // A TS discontinuity may reset the encoder clock. Keep the original
    // composition offsets and join each elementary stream in decode order.
    struct Clock {
        int64_t next = AV_NOPTS_VALUE, shift = 0;
        size_t epoch = 0;
    };
    std::vector<Clock> clocks;
    std::vector<int64_t> boundaries;
    bool hasPacket = false, wrote = false;
    ~Input() {
        av_packet_free(&pkt);
        avformat_close_input(&in);
    }
    void open(const string &path, bool fragmented, AVFormatContext *out, AVMediaType filter) {
        source.open(path, false);
        in = avformat_alloc_context();
        require(in, "Not enough memory");
        in->pb = source.ctx;
        in->flags |= AVFMT_FLAG_CUSTOM_IO;
        in->io_open = [](AVFormatContext *, AVIOContext **, const char *, int, AVDictionary **) {
            return AVERROR(EPERM);
        };
        auto *demux = av_find_input_format(fragmented ? "mov" : "mpegts");
        require(demux && avformat_open_input(&in, nullptr, demux, nullptr) >= 0 &&
                    avformat_find_stream_info(in, nullptr) >= 0,
                "Invalid video segment");
        mapping.resize(in->nb_streams, -1);
        clocks.resize(in->nb_streams);
        bool found = false;
        for (unsigned i = 0; i < in->nb_streams; i++) {
            auto *from = in->streams[i];
            auto type = from->codecpar->codec_type;
            if (type != AVMEDIA_TYPE_AUDIO && type != AVMEDIA_TYPE_VIDEO)
                continue;
            if (filter != AVMEDIA_TYPE_UNKNOWN && filter != type)
                continue;
            auto *to = avformat_new_stream(out, nullptr);
            require(to && avcodec_parameters_copy(to->codecpar, from->codecpar) >= 0, "Invalid media tracks");
            to->codecpar->codec_tag = !boundaries.empty() && from->codecpar->codec_id == AV_CODEC_ID_H264
                                            ? MKTAG('a', 'v', 'c', '3') : 0;
            to->time_base = from->time_base;
            mapping[i] = to->index;
            found = true;
        }
        require(found, "Missing media tracks");
        pkt = av_packet_alloc();
        require(pkt, "Not enough memory");
    }
    AVRational scale() { return in->streams[pkt->stream_index]->time_base; }
    void next(Job &job) {
        hasPacket = false;
        while (true) {
            job.check();
            int result = av_read_frame(in, pkt);
            if (result == AVERROR_EOF)
                return;
            require(result >= 0, "Unable to read segment");
            auto i = pkt->stream_index;
            if (i >= 0 && size_t(i) < mapping.size() && mapping[i] >= 0) {
                hasPacket = true;
                return;
            }
            av_packet_unref(pkt);
        }
    }
    void write(AVFormatContext *out, Job &job) {
        auto timeBase = scale();
        if (!boundaries.empty() && pkt->dts != AV_NOPTS_VALUE) {
            auto &clock = clocks[pkt->stream_index];
            auto epoch = pkt->pos < 0 ? clock.epoch :
                size_t(std::upper_bound(boundaries.begin(), boundaries.end(), pkt->pos) - boundaries.begin());
            if (epoch > clock.epoch && clock.next != AV_NOPTS_VALUE)
                clock.shift = clock.next - pkt->dts;
            clock.epoch = epoch;
            pkt->dts += clock.shift;
            if (pkt->pts != AV_NOPTS_VALUE) pkt->pts += clock.shift;
            clock.next = pkt->dts + std::max<int64_t>(pkt->duration, 1);
        }
        pkt->stream_index = mapping[pkt->stream_index];
        pkt->pos = -1;
        av_packet_rescale_ts(pkt, timeBase, out->streams[pkt->stream_index]->time_base);
        require(av_interleaved_write_frame(out, pkt) >= 0, "Invalid media timestamps");
        wrote = true;
        next(job);
    }
};
struct Mux {
    LocalIO dst;
    AVFormatContext *out = nullptr;
    ~Mux() { avformat_free_context(out); }
    void merge(const string &input, const string &output, const J &plan, Job &job,
               const std::vector<int64_t> &boundaries) {
        dst.open(output, true);
        require(avformat_alloc_output_context2(&out, nullptr, "mp4", nullptr) >= 0, "Unable to create MP4");
        out->pb = dst.ctx;
        out->flags |= AVFMT_FLAG_CUSTOM_IO;
        Input primary, audio;
        primary.boundaries = boundaries;
        bool split = plan.contains("split");
        primary.open(input, plan.at("fragmented"), out, split ? AVMEDIA_TYPE_VIDEO : AVMEDIA_TYPE_UNKNOWN);
        if (split)
            audio.open(input + ".audio", plan.at("audioFragmented"), out, AVMEDIA_TYPE_AUDIO);
        // The source clock can start hours into a TS/fMP4 stream. A positive
        // origin would insert a leading gap before the saved movie's first cue.
        // Keep window anchors and shift both tracks together to preserve A/V sync.
        const bool window = plan.value("playbackWindow", false);
        auto origin = primary.in->start_time;
        if (!window && split && audio.in->start_time != AV_NOPTS_VALUE)
            origin = std::min(origin, audio.in->start_time);
        if (origin != AV_NOPTS_VALUE && (window || origin > 0))
            out->output_ts_offset = -origin;
        require(avformat_write_header(out, nullptr) >= 0, "Unable to package video");
        primary.next(job);
        if (split)
            audio.next(job);
        while (primary.hasPacket || audio.hasPacket) {
            if (!audio.hasPacket || (primary.hasPacket && av_compare_ts(primary.pkt->dts, primary.scale(),
                                                                        audio.pkt->dts, audio.scale()) <= 0))
                primary.write(out, job);
            else
                audio.write(out, job);
        }
        require(primary.wrote && (!split || audio.wrote) && av_write_trailer(out) >= 0, "Incomplete file");
        avio_flush(dst.ctx);
        require(!dst.ctx->error && fflush(dst.file) == 0, "Unable to write. Check available storage.");
    }
};
} // namespace

J playlist(const string &body, bool online) {
    require(body.size() <= 8 * 1024 * 1024 && body.rfind("#EXTM3U", 0) == 0, "Invalid playlist");
    std::istringstream lines(body);
    string line, key, iv, variant, group, subtitleGroup;
    J subtitles = J::array();
    std::map<string, string> tracks;
    J parts = J::array(), variants = J::array();
    uint64_t seq = 0;
    int targetDuration = 0;
    int64_t duration = 0;
    bool ended = false, frag = false, master = false, boundary = false;
    while (std::getline(lines, line)) {
        if (!line.empty() && line.back() == '\r')
            line.pop_back();
        if (line.empty())
            continue;
        if (line.rfind("#EXT-X-STREAM-INF:", 0) == 0) {
            group = attr(line, "AUDIO");
            subtitleGroup = attr(line, "SUBTITLES");
            master = true;
            variant = attr(line, "BANDWIDTH");
        } else if (line.rfind("#EXT-X-MEDIA:", 0) == 0 && attr(line, "TYPE") == "SUBTITLES") {
            if (attr(line,"FORCED") != "YES" && !attr(line,"URI").empty())
                subtitles.push_back({{"group",attr(line,"GROUP-ID")},{"url",attr(line,"URI")},
                                     {"language",attr(line,"LANGUAGE")},{"default",int(attr(line,"DEFAULT")=="YES")}});
        } else if (line.rfind("#EXT-X-MEDIA:", 0) == 0 && attr(line, "TYPE") == "AUDIO") {
            auto name = attr(line, "GROUP-ID");
            if (!tracks.count(name) || attr(line, "DEFAULT") == "YES")
                tracks[name] = attr(line, "URI");
        } else if (line == "#EXT-X-ENDLIST")
            ended = true;
        else if (line.rfind("#EXT-X-TARGETDURATION:", 0) == 0 && online)
            targetDuration = std::stoi(line.substr(22));
        else if (line.rfind("#EXTINF:", 0) == 0) {
            auto seconds = std::stod(line.substr(8));
            require(seconds >= 0 && seconds < 86400, "Invalid segment length");
            duration = int64_t(seconds * 1000 + 0.5);
        } else if (line.rfind("#EXT-X-MEDIA-SEQUENCE:", 0) == 0)
            seq = std::stoull(line.substr(22));
        else if (line.rfind("#EXT-X-KEY:", 0) == 0) {
            auto method = attr(line, "METHOD"), format = attr(line, "KEYFORMAT");
            if (method == "NONE") {
                key.clear();
                iv.clear();
                continue;
            }
            require(method == "AES-128" && (format.empty() || format == "identity"), "Protected video can’t be downloaded");
            key = attr(line, "URI");
            iv = attr(line, "IV");
            require(!key.empty(), "Missing key URL");
        } else if (line.rfind("#EXT-X-MAP:", 0) == 0) {
            require(parts.empty() && key.empty() && attr(line, "BYTERANGE").empty(), "Unsupported initialization segment");
            frag = true;
            parts.push_back({{"url", attr(line, "URI")}});
        } else if (line == "#EXT-X-DISCONTINUITY") {
            require(!frag, "Changing initialization segments is unsupported");
            boundary = true;
        } else if (line.rfind("#EXT-X-BYTERANGE", 0) == 0 ||
                   line.rfind("#EXT-X-SESSION-KEY", 0) == 0 || line == "#EXT-X-GAP")
            throw std::runtime_error("This video can only be streamed");
        else if (line[0] != '#') {
            if (master) {
                variants.push_back({{"url", line},
                                    {"group", group},
                                    {"bandwidth", variant.empty() ? 0 : std::stoll(variant)}});
                if (!subtitleGroup.empty()) variants.back()["subtitleGroup"] = subtitleGroup;
                master = false;
                continue;
            }
            std::ostringstream stream;
            stream << std::hex << std::setw(32) << std::setfill('0') << seq++;
            parts.push_back({{"url", line},
                             {"duration", duration},
                             {"sequence", seq - 1},
                             {"key", key},
                             {"iv", iv.empty() ? stream.str() : iv}});
            if (boundary) parts.back()["boundary"] = true;
            boundary = false;
        }
    }
    if (!variants.empty()) {
        for (auto &item : variants) {
            auto name = str(item, "group");
            if (!name.empty()) {
                require(tracks.count(name) > 0, "Missing audio playlist");
                item["audio"] = tracks[name];
            }
        }
        std::sort(variants.begin(), variants.end(),
                  [](auto &a, auto &b) { return a["bandwidth"] > b["bandwidth"]; });
        J result = {{"variants", variants}};
        for (const auto &track : subtitles)
            if (str(track,"group") == str(variants.front(),"subtitleGroup")) result["subtitleTracks"].push_back(track);
        return result;
    }
    require(online || ended, "Live video can only be streamed");
    require(!parts.empty() && parts.size() <= 20000, "Invalid segment count");
    J result = {{"parts", parts}, {"live", !ended}, {"fragmented", frag}};
    if (!ended && targetDuration > 0 && targetDuration <= 86400)
        result["targetDuration"] = targetDuration;
    return result;
}

std::vector<uint8_t> hls_bytes(const string &file, const J &part, const string &cachedKey) {
    std::ifstream src(file, std::ios::binary | std::ios::ate);
    auto length = src.tellg();
    require(length > 0 && length <= 64 * 1024 * 1024, "Invalid segment size");
    src.seekg(0);
    std::vector<uint8_t> bytes(size_t(length), 0);
    require(bool(src.read(reinterpret_cast<char *>(bytes.data()), length)), "Missing segment");
    if (!str(part, "key").empty()) {
        string key = cachedKey;
        if (key.empty()) {
            std::ifstream k(file + ".key", std::ios::binary);
            key.resize(16);
            require(k.read(key.data(), 16) && k.peek() == EOF, "Invalid segment key");
        }
        HlsCipher(key, str(part, "iv")).decrypt(bytes, true);
    }
    return bytes;
}

void merge_hls(const string &base, const J &plan, Job &job) {
    const auto &parts = plan.at("parts");
    const auto joined = base + ".joined";
    struct Cleanup {
        string path;
        ~Cleanup() { std::remove(path.c_str()); }
    } cleanup{joined}, audioCleanup{joined + ".audio"};
    std::vector<int64_t> boundaries;
    std::ofstream out(joined, std::ios::binary);
    for (size_t i = 0; i < parts.size(); ++i) {
        job.check();
        if (i == plan.value("split", parts.size())) {
            out.close();
            require(!out.fail(), "Not enough storage");
            out.open(joined + ".audio", std::ios::binary);
        }
        auto file = base + (plan.value("nested", false) ? ".parts/" : ".") + std::to_string(i);
        if (parts[i].value("boundary", false) && i > 0) {
            require(!plan.contains("split") && !plan.value("fragmented", false), "Timeline changes are unsupported for separate tracks");
            boundaries.push_back(out.tellp());
        }
        auto bytes = hls_bytes(file, parts[i]);
        out.write(reinterpret_cast<char *>(bytes.data()), bytes.size());
        require(out.good(), "Not enough storage");
        job.percent = int(i * 85 / parts.size());
    }
    out.close();
    require(!out.fail(), "Not enough storage");
    Mux mux;
    mux.merge(joined, base, plan, job, boundaries);
}
} // namespace kt
