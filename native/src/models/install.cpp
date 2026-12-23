#include "core.hpp"
#include "hash.hpp"
#include "install.hpp"
#include "job.hpp"
#include "bzlib.h"
#include <array>
#include <fstream>
#include <sys/stat.h>
#include <unistd.h>

namespace kt {
static int64_t size(const string &path) {
    struct stat info{};
    return !lstat(path.c_str(), &info) && S_ISREG(info.st_mode) ? info.st_size : -1;
}

string model_dir(const string &root, const J &m) {
    return root + "/models/" + str(m, "id") + "/" + str(m, "revision");
}
bool ready(const string &root, const J &m) {
    auto base = model_dir(root, m);
    for (auto &a : m["artifacts"])
        for (auto &f : a["installedFiles"])
            if (size(base + "/" + str(f, "path")) != f["bytes"])
                return false;
    return true;
}

static void extract(const string &src, const string &dir, const J &artifact, Job &job) {
    std::unique_ptr<BZFILE, decltype(&BZ2_bzclose)> archive(BZ2_bzopen(src.c_str(), "rb"), BZ2_bzclose);
    require(bool(archive), "Unable to read model archive");
    std::array<char, 65536> data{};
    auto read = [&](int count) {
        job.check();
        require(BZ2_bzread(archive.get(), data.data(), count) == count, "Incomplete model archive");
    };
    // The archive is already hash-pinned. Only paths from the embedded manifest may be written.
    for (;;) {
        read(512);
        if (!data[0])
            break;
        string name(data.data(), strnlen(data.data(), 100));
        data[136] = 0;
        auto length = std::stoull(data.data() + 124, nullptr, 8);
        std::ofstream out;
        for (auto &file : artifact["installedFiles"]) {
            const string rel = str(file, "path");
            if (name != str(artifact, "archivePrefix") + rel)
                continue;
            require((data[156] == '0' || data[156] == 0) && file["bytes"] == length, "Invalid model file");
            out.open(dir + "/" + rel, std::ios::binary);
            require(out.good(), "Not enough storage to extract model");
        }
        while (length) {
            size_t n = std::min<size_t>(length, data.size());
            read(int((n + 511) / 512 * 512));
            if (out.is_open()) {
                out.write(data.data(), n);
                require(out.good(), "Not enough storage to extract model");
            }
            length -= n;
        }
    }
}

void install(const string &root, const J &m, Job &job) {
    const auto dest = model_dir(root, m), stage = dest + ".staging";
    mkdir((root + "/models").c_str(), 0700);
    mkdir((root + "/models/" + str(m, "id")).c_str(), 0700);
    auto clear = [&](const string &dir) {
        for (auto &a : m["artifacts"])
            for (auto &f : a["installedFiles"])
                unlink((dir + "/" + str(f, "path")).c_str());
        rmdir((dir + "/tokenizer").c_str());
        rmdir(dir.c_str());
    };
    // Recover a direct artifact if the process stopped during verification.
    auto restore = [&] {
        for (auto &a : m["artifacts"]) {
            if (a["archiveType"] == "tar.bz2")
                continue;
            auto input = root + "/incoming/" + str(a, "artifactId");
            auto temp = stage + "/" + str(a["installedFiles"][0], "path");
            if (access(input.c_str(), F_OK) != 0)
                rename(temp.c_str(), input.c_str());
        }
    };
    restore();
    clear(stage);
    require(mkdir(stage.c_str(), 0700) == 0, "Unable to create model folder");
    try {
        for (auto &a : m["artifacts"]) {
            string src = root + "/incoming/" + str(a, "artifactId");
            require(size(src) == a["transferSizeBytes"] && hash_file(src, job) == a["sha256"],
                    "Verification failed. Download the model again.", "model_verification_failed");
            job.percent = 35;
            for (auto &f : a["installedFiles"])
                if (str(f, "path").rfind("tokenizer/", 0) == 0)
                    mkdir((stage + "/tokenizer").c_str(), 0700);
            if (a["archiveType"] == "tar.bz2")
                extract(src, stage, a, job);
            else
                require(!rename(src.c_str(), (stage + "/" + str(a["installedFiles"][0], "path")).c_str()),
                        "Unable to install model");
            job.percent = 75;
            for (auto &f : a["installedFiles"]) {
                auto file = stage + "/" + str(f, "path");
                require(size(file) == f["bytes"] && hash_file(file, job) == f["sha256"], "Model file verification failed", "model_verification_failed");
            }
        }
        job.check();
        clear(dest + ".old");
        bool previous = rename(dest.c_str(), (dest + ".old").c_str()) == 0;
        if (rename(stage.c_str(), dest.c_str())) {
            if (previous)
                rename((dest + ".old").c_str(), dest.c_str());
            throw std::runtime_error("Unable to save model");
        }
        clear(dest + ".old");
        for (auto &a : m["artifacts"])
            unlink((root + "/incoming/" + str(a, "artifactId")).c_str());
    } catch (...) {
        restore();
        clear(stage);
        throw;
    }
}
} // namespace kt
