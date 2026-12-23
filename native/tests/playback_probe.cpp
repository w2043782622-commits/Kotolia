// Run in an isolated library containing media/sample.mp4 and the pinned models.
// The fixture has exactly two 30-second windows. Never emit subtitle text.
#include "bridge/work.hpp"
#include "hash.hpp"
#include "database/database.hpp"
#include "inference/separation.hpp"
#include "kotolia_core.h"
#include <chrono>
#include <cmath>
#include <future>
#include <iostream>
#include <thread>
#include <sys/resource.h>

namespace {
using namespace kt;
using Clock = std::chrono::steady_clock;
using namespace std::chrono_literals;

int64_t ms(Clock::time_point from) {
    return std::chrono::duration_cast<std::chrono::milliseconds>(Clock::now() - from).count();
}

J call(const string &root, const J &q) {
    auto raw = kt_call(root.c_str(), q.dump().c_str());
    require(raw, "Missing reply");
    std::unique_ptr<char, decltype(&kt_free)> owner(raw, kt_free);
    auto result = J::parse(raw);
    require(!result.contains("error"), result.value("errorCode", "failure"));
    return result;
}

void stop_test(const string &root) {
    Work work;
    auto &job = work.job();
    auto split = make_separator(root, job);
    std::vector<float> pcm(4 * 16000);
    for (size_t i = 0; i < pcm.size(); ++i) pcm[i] = float(.2 * sin(.1 * i) + .1 * sin(.05 * i));
    for (bool seek : {false, true, false}) {
        job.cancel = false;
        work.follow({{"session","probe"}});
        auto worker = std::async(std::launch::async, [&] {
            try {
                split(pcm.data(), int(pcm.size()));
            } catch (const Failure &e) { return string(e.code) == "cancelled"; }
            return false;
        });
        std::this_thread::sleep_for(80ms);
        require(worker.wait_for(0ms) != std::future_status::ready, "Split finished before test");
        auto start = Clock::now();
        Work::control(seek ? "interruptWindow" : "cancel", {{"session","probe"}});
        require(worker.get(), "Split was not interrupted");
        std::cout << J{{"operation", seek ? "seek" : "stop"}, {"exit_ms", ms(start)}}.dump() << std::endl;
    }
}

void playback(const string &root, bool pipeline, bool overlap, const string &backend) {
    auto media = call(root, {{"op", "add"}, {"path", "media/sample.mp4"}, {"title", "Fixture"}});
    string key = str(media, "id");
    auto token = std::to_string(Clock::now().time_since_epoch().count());
    J q{{"op","watch"},{"id",key},{"session","probe"},{"vodKey",token},{"windowCount",2},
        {"model","sensevoice-small-int8"},{"vad","silero-vad-16k-2025"},{"overlapOnly",overlap},
        {"translationBackend",backend},{"llm","qwen3.5-0.8b-q4_k_m"},{"contextLines",10},
        {"language","auto"},{"target","zh-CN"},{"foreignOnly",true},{"pipeline",pipeline}};
    auto start = Clock::now();
    int64_t first = -1, splitMs = 0;
    for (int index = 0; index < 2; ++index) {
        q["anchor"] = index * 30000;
        q["windowEnd"] = (index + 1) * 30000;
        q["nextWindowEnd"] = index == 0 ? 60000 : 0;
        auto part = Clock::now();
        auto reply = std::async(std::launch::async, [&] { return call(root, q); });
        auto prev = part;
        string phase;
        while (reply.wait_for(25ms) != std::future_status::ready) {
            auto status = Work::control("status", {});
            if (first < 0 && status.at("firstTranslation") == true) first = ms(start);
            if (str(status, "phase") == "separate") splitMs += ms(prev);
            prev = Clock::now();
            if (phase != str(status, "phase")) {
                phase = str(status, "phase");
                std::cout << J{{"phase",phase},{"ms",ms(start)}}.dump() << std::endl;
            }
        }
        const auto result = reply.get();
        require(!result.value("cached", false), "Unexpected translation cache hit");
        require(result.value("prefetched", false) == (pipeline && index == 0), "Wrong lookahead");
        std::cout << J{{"window",index},{"ms",ms(part)}}.dump() << std::endl;
    }
    const auto total = ms(start);
    auto view = call(root, {{"op","studio"},{"id",key}});
    int pairs = 0, translated = 0, identified = 0;
    string output;
    for (const auto &row : view.at("rows")) {
        pairs += row.value("overlap",0);
        translated += !str(row,"translation").empty();
        identified += !str(row,"speaker").empty();
        output += row.at("start").dump() + row.at("end").dump() + str(row,"text") + str(row,"translation");
    }
    Database db(root + "/kotolia.sqlite");
    auto meta = db.query("SELECT instr(prompt_version,':fallback')>0 AS fallback FROM translation_runs WHERE id=?",
                         {view.at("translation")});
    struct rusage usage{};
    getrusage(RUSAGE_SELF, &usage);
    std::cout << J{{"pipeline",pipeline},{"total_ms",total},{"first_ms",first},{"separation_phase_ms",splitMs},
                   {"rows",view["rows"].size()},{"translated",translated},{"overlap_rows",pairs},
                   {"named",identified},{"backend",backend},{"fallback",meta.at(0).at("fallback")},
                   {"fixture_checksum",hash_text(output)},{"maxrss",usage.ru_maxrss}}.dump() << std::endl;
    require(identified == 0 && translated == int(view["rows"].size()) && translated > 0, "Incomplete subtitles");
}
} // namespace

int main(int argc, char **argv) try {
    if (argc < 3) return 2;
    const kt::string root = argv[1], mode = argv[2];
    if (mode == "stop") stop_test(root);
    else if (mode == "serial" || mode == "pipeline" || mode == "plain" || mode == "plain-serial")
        playback(root, mode == "pipeline" || mode == "plain", mode == "serial" || mode == "pipeline",
                 argc > 3 ? argv[3] : "cpu");
    else return 2;
    return 0;
} catch (const std::exception &e) {
    std::cerr << "Probe failed: " << e.what() << std::endl;
    return 1;
}
