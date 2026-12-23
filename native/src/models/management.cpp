#include "bridge/command.hpp"
#include "hash.hpp"
#include "catalog.hpp"
#include "install.hpp"
#include "retirement.hpp"
#include "inference/translation.hpp"
#include "bridge/work.hpp"
#include <regex>
#include <sys/stat.h>
#include <unistd.h>

namespace kt {
J Command::models() {
    if (op == "migrate") {
        Work work;
        retire_models(root, db);
        auto legacy =
            sql("SELECT * FROM installed_models WHERE local_dir_path LIKE 'objects/%' AND status='ready'");
        if (legacy.empty())
            return J::object();
        auto &job = work.job();
        int adopted = 0;
        for (const auto &row : legacy) {
            string rel = row["local_dir_path"];
            if (!std::regex_match(rel, std::regex("objects/[A-Fa-f0-9-]{32,36}")))
                continue;
            for (const auto &m : catalog()["models"]) {
                if (m["id"] != row["model_id"] || m["revision"] != row["revision"])
                    continue;
#ifdef __ANDROID__
                auto old = root + "/../no_backup/models/" + rel;
#else
                auto old = root + "/models/" + rel;
#endif
                auto dest = model_dir(root, m);
                struct stat info{};
                // A prior attempt may have stopped after the atomic rename.
                bool pending = !lstat(old.c_str(), &info);
                auto source = pending ? old : dest;
                if (lstat(source.c_str(), &info) || !S_ISDIR(info.st_mode))
                    continue;
                bool verified = true;
                for (auto &a : m["artifacts"])
                    for (auto &f : a["installedFiles"]) {
                        auto file = source + "/" + str(f, "path");
                        if (lstat(file.c_str(), &info) || !S_ISREG(info.st_mode) ||
                            info.st_size != f["bytes"] || hash_file(file, job) != f["sha256"])
                            verified = false;
                    }
                if (!verified)
                    continue;
                if (pending) {
                    mkdir((root + "/models").c_str(), 0700);
                    mkdir((root + "/models/" + str(m, "id")).c_str(), 0700);
                    if (rename(source.c_str(), dest.c_str()))
                        continue;
                }
                sql("UPDATE installed_models SET local_dir_path=? WHERE model_id=? AND revision=?",
                    {dest.substr(root.size() + 1), m["id"], m["revision"]});
                adopted++;
            }
        }
        return {{"adopted", adopted}};
    }
    Work work;
    auto &job = work.job();
    auto &m = model(id);
    if (m["category"] == "translation") release_translation();
    if (op == "install") {
        install(root, m, job);
        int64_t size = 0;
        J hashes = J::object();
        for (auto &a : m["artifacts"])
            for (auto &f : a["installedFiles"]) {
                size += f["bytes"].get<int64_t>();
                hashes[str(f, "path")] = f["sha256"];
            }
        sql("INSERT OR REPLACE INTO "
            "installed_models(model_id,revision,category,engine,local_dir_path,installed_size_bytes,"
            "verified_sha256_json,status) VALUES(?,?,?,?,?,?,?,'ready')",
            {id, m["revision"], m["category"], m["engine"], model_dir(root, m).substr(root.size() + 1),
             size, hashes.dump()});
    } else {
        auto dir = model_dir(root, m);
        for (auto &a : m["artifacts"])
            for (auto &f : a["installedFiles"])
                unlink((dir + "/" + str(f, "path")).c_str());
        rmdir((dir + "/tokenizer").c_str());
        rmdir(dir.c_str());
        sql("DELETE FROM installed_models WHERE model_id=? AND revision=?", {id, m["revision"]});
    }
    return J::object();
}
} // namespace kt
