#pragma once
#include "job.hpp"
#include "database/voiceprints.hpp"
#include "separation.hpp"
#include "speaker_windows.hpp"

namespace kt {
struct SpeakerMatches {
    SpeakerReferences references;
    std::vector<Voiceprint> updates;
};

Embed make_embedder(const string &root);

// Local speaker numbers start over in every PyAnnote call. Reassign them
// one-to-one before rendering subtitles or attributing separated waveforms.
SpeakerMatches match_speakers(std::vector<Voice> &people, const SpeechSlice &slice,
                              const std::vector<Voiceprint> &known, int &next,
                              const Embed &embed, Job &job);
} // namespace kt
