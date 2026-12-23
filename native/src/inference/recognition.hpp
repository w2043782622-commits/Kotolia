#pragma once
#include "media/input.hpp"
#include "job.hpp"
#include "database/voiceprints.hpp"
#include "separation.hpp"

namespace kt {
struct SpeakerBatch {
    std::vector<J> rows;
    std::vector<Voiceprint> updates;
    int64_t throughMs = 0;
};
struct SpeakerSession {
    std::vector<Voiceprint> known;
    int next = 0;
    int64_t resumeMs = 0;
    std::function<void(const SpeakerBatch &)> commit;
    // The app uses the catalog-backed implementation. The local quality
    // probe can supply an experimental splitter without a public model path.
    Split split;
    // Only for re-decoding one member of a previously separated cue pair.
    bool knownOverlap = false;
};

// Plain recognition publishes immediately. Speaker recognition commits a
// bounded batch with its voice updates and the exact exclusive resume point.
void transcribe(const string &root, const string &file, const J &request, Job &job, Publish publish,
                const MediaInput &source, SpeakerSession *speakers);
} // namespace kt
