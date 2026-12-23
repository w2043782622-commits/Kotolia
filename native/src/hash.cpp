#include "hash.hpp"
#include "job.hpp"
extern "C" {
#include "sha256.h"
}
#include <array>
#include <fstream>

namespace kt {
static string finish_hash(SHA256_CTX &ctx) {
    unsigned char bytes[32];
    sha256_final(&ctx, bytes);
    string result;
    for (auto byte : bytes) {
        const char *digits = "0123456789abcdef";
        result += digits[byte >> 4];
        result += digits[byte & 15];
    }
    return result;
}

string hash_text(const string &text) {
    SHA256_CTX ctx;
    sha256_init(&ctx);
    sha256_update(&ctx, reinterpret_cast<const unsigned char *>(text.data()), text.size());
    return finish_hash(ctx);
}

string hash_file(const string &path, Job &job) {
    std::ifstream in(path, std::ios::binary);
    require(in.good(), "Incomplete model file");
    std::array<unsigned char, 65536> bytes;
    SHA256_CTX ctx;
    sha256_init(&ctx);
    while (in) {
        job.check();
        in.read(reinterpret_cast<char *>(bytes.data()), bytes.size());
        sha256_update(&ctx, bytes.data(), in.gcount());
    }
    require(in.eof(), "Unable to read model");
    return finish_hash(ctx);
}
} // namespace kt
