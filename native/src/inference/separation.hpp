#pragma once
#include "job.hpp"
#include "core.hpp"
#include <array>
#include <map>
#include <vector>

namespace kt {
struct Voice {
    int64_t start, end;
    int speaker;
};
struct Transcript {
    string text, language;
};
using Recognize = std::function<Transcript(const float *, int)>;
using Embed = std::function<std::vector<float>(const float *, int)>;
using DualTracks = std::array<std::vector<float>, 2>;
using Split = std::function<DualTracks(const float *, int)>;
using SpeakerReferences = std::map<int, std::vector<float>>;
Split make_separator(const string &root, Job &job);
DualTracks filter_tracks(const float *pcm, int count, DualTracks tracks);
void set_speaker(J &row, int speaker);
double cosine(const std::vector<float> &a, const std::vector<float> &b);
// Publish a pair together so cancellation or a database error cannot leave half a turn.
void separate_turns(const string &root, const std::vector<float> &pcm, const std::vector<Voice> &people,
                    const SpeakerReferences &references, const Embed &embed, Split &split,
                    const std::vector<J> &rows, Job &job, Recognize recognize, Publish publish,
                    bool identify = true);
} // namespace kt
