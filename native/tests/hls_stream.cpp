#include "core.hpp"
#include "network/stream.hpp"
#include "job.hpp"
#include "kotolia_core.h"


using namespace kt;

static J call(J args) {
    args["op"] = "streamCipher";
    auto raw = kt_call(".", args.dump().c_str());
    auto result = J::parse(raw);
    kt_free(raw);
    return result;
}

int main() {
    // OpenSSL AES-128-CBC with key 00..0f and IV 3.
    const uint8_t encrypted[] = {
        0x68, 0xf0, 0x9f, 0x31, 0xfc, 0xab, 0x59, 0x75, 0x61, 0xa3, 0xd9, 0xfd,
        0x3d, 0x52, 0x63, 0xfc, 0xf6, 0xca, 0x5b, 0xb2, 0x88, 0x2a, 0x2e, 0x11,
        0xa6, 0xad, 0x58, 0x58, 0x20, 0x70, 0x1d, 0x5e, 0x00, 0x22, 0x99, 0x61,
        0xba, 0x8c, 0x13, 0xc1, 0xd7, 0x91, 0xff, 0xad, 0x34, 0xa4, 0x4b, 0x2b};
    J key = J::array();
    for (int i = 0; i < 16; ++i) key.push_back(i);
    J begin = {{"session", "test"}, {"key", key}, {"iv", "0x3"}};
    J finish = {{"session", "test"}, {"finish", true}};
    require(call(begin).contains("error"), "Accepted stale session");
    {
        InputStream stream("test");
        std::vector<uint8_t> block(1024 * 1024);
        for (int i = 0; i < 4; ++i)
            require(kt_stream_push("test", block.data(), int(block.size())) == 1, "Fill queue");
        require(call(begin).empty(), "Start with full queue");
        require(kt_stream_push("test", encrypted, 48) == 0, "Missing backpressure");
        Job job;
        for (int i = 0; i < 4; ++i)
            require(stream.read(block.data(), block.size(), job) == int(block.size()), "Drain queue");
        require(kt_stream_push("test", encrypted, 48) == 1 && call(finish).empty(), "Retry");
        require(stream.read(block.data(), block.size(), job) == 32 &&
                string((char *)block.data(), 32) == "Kotolia overlapping reads / segm", "Retry corrupted CBC state");
    }
    for (int step : {1, 15, 16, 17, 32, 48}) {
        InputStream stream("test");
        for (int n = 0; n < 2; ++n) {
            require(call(begin).empty(), "Start segment");
            for (int i = 0; i < 48; i += step)
                require(kt_stream_push("test", encrypted + i, std::min(48 - i, step)) == 1, "Push");
            require(call(finish).empty(), "Finish segment");
            require(kt_stream_push("test", encrypted, 1) == 1, "Clear part");
        }
        require(kt_stream_push("test", nullptr, 0) == 1, "End stream");
        Job job;
        string output;
        uint8_t bytes[11];
        while (int n = stream.read(bytes, sizeof(bytes), job)) output.append((char *)bytes, n);
        string part = "Kotolia overlapping reads / segment one.h";
        require(output == part + part, "Unexpected plaintext");
    }
    {
        InputStream stream("test");
        require(call(begin).empty(), "Start interrupted segment");
        require(kt_stream_push("test", encrypted, 15) == 1, "Truncated block");
        require(call(finish).contains("error"), "Accepted truncated segment");
    }
    {
        InputStream stream("test");
        begin["key"][0] = 99;
        require(call(begin).empty(), "Start new segment");
        require(kt_stream_push("test", encrypted, 48) == 1, "Push wrong key");
        require(call(finish)["errorCode"] == "segment_verification_failed", "Accepted invalid padding");
    }
}
