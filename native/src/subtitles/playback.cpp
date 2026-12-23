#include "media/input.hpp"
#include "media/links.hpp"
#include "inference/translation.hpp"
#include "caption_task.hpp"
#include "job.hpp"
#include "playback_translation.hpp"
#include "speaker_session.hpp"
#include "playback_store.hpp"
#include "subtitle_language.hpp"
#include <future>

namespace kt {
namespace {
// A worker may read a local file (or pread the borrowed descriptor) but never
// owns SQLite. The caller commits a complete window only after joining it.
SpeakerBatch recognize_window(const string &root, const string &file, const J &options,
                              Job &job, const MediaInput &source, SpeakerSession &session) {
    SpeakerBatch pending;
    if (!options.value("overlapOnly", false) && !options.value("speakers", false)) {
        transcribe(root, file, options, job, [&](const J &row) { pending.rows.push_back(row); }, source, nullptr);
        job.check();
        return pending;
    }
    session.commit = [&](const SpeakerBatch &part) {
        pending.rows.insert(pending.rows.end(), part.rows.begin(), part.rows.end());
        pending.updates.insert(pending.updates.end(), part.updates.begin(), part.updates.end());
    };
    transcribe(root, file, options, job, {}, source, &session);
    job.check();
    return pending;
}

string playback_file(const CaptionTask &task, bool local) {
    const auto &item = task.media[0];
    if (local) {
        auto path = str(item, "local_path");
        require(valid_path(path) && !str(task.q, "vodKey").empty(), "Invalid local video");
        return task.root + "/" + path;
    }
    // A background download converts the same library row between caption windows.
    const auto type = str(item, "source_type");
    require(type == "online_stream" || (type == "downloaded" && media_source(str(item, "source_url"))),
            "Select online media");
    return {};
}

// Only the calling thread commits the prefetched batch, after joining the decoder.
class PlaybackPrefetch {
    std::future<SpeakerBatch> ahead;
    int64_t next, end;
    bool eligible;

public:
    PlaybackPrefetch(const PlaybackOptions &plan, PlaybackStore &store, bool pipeline)
        : next(plan.q.value("windowEnd", 0LL)), end(plan.q.value("nextWindowEnd", 0LL)),
          eligible(pipeline && plan.anchor >= 0 && next > plan.anchor && next - plan.anchor == 30000 &&
                   end > next && end - next <= 30000 && next / 30000 < plan.windows && store.untouched(next)) {}

    void start(const string &root, const string &file, const J &q, Job &job, const MediaInput &source) {
        if (!eligible) return;
        auto following = q;
        following["anchor"] = next;
        following["windowEnd"] = end;
        try {
            ahead = std::async(std::launch::async, [&root, &file, &job, &source, following = std::move(following)] {
                SpeakerSession session;
                return recognize_window(root, file, following, job, source, session);
            });
        } catch (const std::system_error &) {
            // Thread creation failed. The next watch request will read this window.
        }
    }

    void cancel(Job &job) {
        if (!ahead.valid()) return;
        job.requestCancel();
        ahead.wait();
    }

    bool commit(Job &job, PlaybackStore &store) {
        if (!ahead.valid()) return false;
        job.readyWindowEnd = next;
        auto pending = ahead.get();
        job.check();
        store.commitBatch(job, pending, next);
        return true;
    }
};

class PlaybackTranslation {
    CaptionTask &task;
    PlaybackStore &store;
    const string &file;
    const int context;
    J options, history;
    int written = 0;
    bool deferred = false;

    void translateRow(const Translator &translate, const J &row, SavedCue saved, size_t index) {
        if (context > 0) options["previous"] = previous_lines(history, index, context);
        if (saved.translated) return;
        auto text = str(row, "text");
        const bool keep = task.q.value("foreignOnly", false) && already_in_target(text, task.target, str(row, "lang"));
        auto result = keep ? text : translate(text);
        task.recordFallback();
        store.saveTranslation(saved.id, result);
        ++written;
        task.job.firstTranslation = true;
    }

    void sequential(const Translator &translate) {
        if (store.recognized()) return;
        transcribe(task.root, file, task.q, task.job, [&](const J &row) {
            const auto saved = store.persist(row, bool(translate));
            if (!translate) return;
            history.push_back(row);
            translateRow(translate, row, saved, history.size() - 1);
            if (int(history.size()) > context) history.erase(history.begin());
        }, task.source, nullptr);
    }

    // Persist every source line. Translate the first relevant cue before the decoder finishes.
    void recognizeCurrent(const Translator &translate) {
        if (store.recognized()) return;
        bool first = true;
        transcribe(task.root, file, task.q, task.job, [&](const J &row) {
            const auto saved = store.persist(row, true);
            if (!first) return;
            history.push_back(row);
            if (!saved.translated && row.at("end").get<int64_t>() > task.job.playhead.load()) {
                first = false;
                translateRow(translate, row, saved, history.size() - 1);
            }
        }, task.source, nullptr);
        task.job.check();
        store.markRecognized();
    }

    void translateBacklog(const Translator &translate, size_t previous) {
        auto rows = store.windowRows();
        // Context stays chronological even when dispatch order changes.
        history.erase(history.begin() + previous, history.end());
        for (const auto &row : rows) history.push_back(row);
        TranslationQueue queue(rows);
        while (queue.size()) {
            task.job.check();
            const auto position = task.job.playhead.load();
            const auto i = queue.next(position, 1).front();
            if (task.q.value("deferPast", false) && rows[i].at("end").get<int64_t>() <= position) {
                deferred = true;
                break;
            }
            translateRow(translate, rows[i], {rows[i].at("id"), false}, previous + i);
        }
    }

public:
    PlaybackTranslation(CaptionTask &task, PlaybackStore &store, const string &file, int context)
        : task(task), store(store), file(file), context(context), options(task.q), history(store.previousRows()) {
        options["model"] = store.translationModel();
        options["target"] = task.target;
    }

    J process(const PlaybackOptions &plan, bool pipeline) {
        PlaybackPrefetch prefetch(plan, store, pipeline);
        try {
            if (store.translationModel().empty()) {
                sequential({});
            } else {
                with_translator(task.root, options, task.job, [&](Translator translate) {
                    if (!plan.vod || !translate) return sequential(translate);
                    const auto previous = history.size();
                    recognizeCurrent(translate);
                    prefetch.start(task.root, file, task.q, task.job, task.source);
                    translateBacklog(translate, previous);
                });
            }
        } catch (...) {
            prefetch.cancel(task.job);
            throw;
        }
        // The next watch request still owns translation and its completion marker.
        if (prefetch.commit(task.job, store))
            return {{"cached", false}, {"prefetched", true}, {"deferred", deferred}};
        return store.finish(written, deferred);
    }
};
} // namespace

J CaptionTask::playback() {
    const bool local = q.at("op") == "watch";
    const auto file = playback_file(*this, local);
    work.follow(q, !str(q, "llm").empty());
    if (q.contains("regenerate")) return regenerate(file);

    const PlaybackOptions plan{q, local};
    PlaybackStore store(*this, plan);
    if (auto cached = store.prepare(root)) return *cached;

    const bool pipeline = local && plan.vod && (!plan.people || plan.overlapOnly) && !store.translationModel().empty() &&
                          q.value("pipeline", false) && q.value("nextWindowEnd", 0LL) > 0;
    if (plan.people && !store.recognized()) {
        auto session = plan.overlapOnly ? SpeakerSession{} : speaker_session(db, run);
        auto pending = recognize_window(root, file, q, job, source, session);
        store.commitBatch(job, pending, plan.anchor);
    }
    PlaybackTranslation translation(*this, store, file, plan.context);
    return translation.process(plan, pipeline);
}
} // namespace kt
