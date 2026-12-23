#pragma once
#include "core.hpp"
#include <array>
#include <memory>
extern "C" {
#include <libavutil/aes.h>
#include <libavutil/mem.h>
}

namespace kt {
// AES-128 identity segments only. Each segment has its own CBC chain.
class HlsCipher {
    std::unique_ptr<AVAES, decltype(&av_free)> aes{av_aes_alloc(), av_free};
    std::array<uint8_t, 16> iv{};
    std::vector<uint8_t> tail;
public:
    HlsCipher(const string &key, string hex) {
        require(key.size() == 16, "Invalid segment key");
        if (hex.rfind("0x", 0) == 0 || hex.rfind("0X", 0) == 0)
            hex.erase(0, 2);
        require(!hex.empty() && hex.size() <= 32 &&
                    hex.find_first_not_of("0123456789abcdefABCDEF") == string::npos,
                "Invalid segment encryption settings");
        hex = string(32 - hex.size(), '0') + hex;
        for (size_t j = 0; j < iv.size(); ++j)
            iv[j] = uint8_t(std::stoi(hex.substr(2 * j, 2), nullptr, 16));
        require(aes && av_aes_init(aes.get(), reinterpret_cast<const uint8_t *>(key.data()), 128, 1) == 0,
                "Decryption failed");
    }

    void decrypt(std::vector<uint8_t> &bytes, bool final) {
        require(!bytes.empty() && bytes.size() % 16 == 0, "Invalid segment encryption settings");
        av_aes_crypt(aes.get(), bytes.data(), bytes.data(), int(bytes.size() / 16), iv.data(), 1);
        if (!final) return;
        int padding = bytes.back();
        require(padding > 0 && padding <= 16 &&
                    std::all_of(bytes.end() - padding, bytes.end(), [&](int n) { return n == padding; }),
                "Segment verification failed", "segment_verification_failed");
        bytes.resize(bytes.size() - padding);
    }

    // Network reads can split a block. Keep the final block until padding can be checked.
    std::vector<uint8_t> push(const uint8_t *data, size_t count) {
        std::vector<uint8_t> bytes;
        bytes.reserve(tail.size() + count);
        bytes.insert(bytes.end(), tail.begin(), tail.end());
        bytes.insert(bytes.end(), data, data + count);
        const auto n = (bytes.size() - 1) / 16 * 16;
        tail.assign(bytes.begin() + n, bytes.end());
        bytes.resize(n);
        if (n) decrypt(bytes, false);
        return bytes;
    }
    std::vector<uint8_t> finish() {
        decrypt(tail, true);
        return std::move(tail);
    }
};
} // namespace kt
