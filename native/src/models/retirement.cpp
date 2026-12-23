#include "catalog.hpp"
#include "retirement.hpp"
#include <cerrno>
#include <fcntl.h>
#include <regex>
#include <unistd.h>

namespace kt {
namespace {
// Only remove named files in the bundled retirement list. Never traverse a
// symlink, recursively remove a model tree or trust file paths from SQLite.
struct Directory {
    int fd;
    int error;
    Directory(int parent, const string &name)
        : fd(openat(parent, name.c_str(), O_DIRECTORY | O_RDONLY | O_NOFOLLOW | O_CLOEXEC)),
          error(fd < 0 ? errno : 0) {}
    Directory(const Directory &) = delete;
    ~Directory() { if (fd >= 0) close(fd); }

    bool removeFile(const string &name) const {
        if (fd < 0) return error == ENOENT;
        auto slash = name.find('/');
        if (slash != string::npos) {
            Directory sub(fd, name.substr(0, slash));
            return sub.removeFile(name.substr(slash + 1));
        }
        return unlinkat(fd, name.c_str(), 0) == 0 || errno == ENOENT;
    }

    bool clearRevision(const string &name, const J &files) const {
        if (fd < 0) return error == ENOENT;
        Directory revision(fd, name);
        if (revision.fd < 0) return revision.error == ENOENT;
        bool removed = true;
        for (const auto &file : files) removed &= revision.removeFile(file.get<string>());
        unlinkat(revision.fd, "tokenizer", AT_REMOVEDIR);
        unlinkat(fd, name.c_str(), AT_REMOVEDIR);
        return removed;
    }
};
} // namespace

void retire_models(const string &root, Database &db) {
    Directory models(AT_FDCWD, root + "/models"), incoming(AT_FDCWD, root + "/incoming");
    for (const auto &m : catalog().at("retiredModels")) {
        const auto id = str(m, "id"), revision = str(m, "revision");
        for (const auto &item : m.at("incoming")) {
            const auto key = item.get<string>();
            incoming.removeFile(key);
            incoming.removeFile(key + ".resume");
        }
        if (models.fd < 0 && models.error != ENOENT) continue;
        bool removed = true;
        if (models.fd >= 0) {
            Directory parent(models.fd, id);
            for (const auto suffix : {"", ".staging", ".old"})
                removed &= parent.clearRevision(revision + suffix, m.at("files"));
            unlinkat(models.fd, id.c_str(), AT_REMOVEDIR);
        }
        if (!removed) continue;
        const auto rows = db.query("SELECT local_dir_path FROM installed_models WHERE model_id=? AND revision=?",
                                   {id, revision});
        for (const auto &row : rows) {
            const auto path = str(row, "local_dir_path");
            if (path.rfind("objects/", 0) == 0) {
                if (!std::regex_match(path, std::regex("objects/[A-Fa-f0-9-]{32,36}"))) continue;
                if (!db.query("SELECT 1 FROM installed_models WHERE local_dir_path=? AND "
                              "(model_id<>? OR revision<>?) LIMIT 1", {path, id, revision}).empty()) continue;
#ifdef __ANDROID__
                Directory legacy(AT_FDCWD, root + "/../no_backup/models");
                if (legacy.fd < 0 && legacy.error != ENOENT) continue;
                const auto &base = legacy;
#else
                const auto &base = models;
#endif
                if (base.fd >= 0) {
                    Directory objects(base.fd, "objects");
                    if (!objects.clearRevision(path.substr(8), m.at("files"))) continue;
                }
            }
            db.query("DELETE FROM installed_models WHERE model_id=? AND revision=? AND local_dir_path=?",
                     {id, revision, path});
        }
    }
}
} // namespace kt
