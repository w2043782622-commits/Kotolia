#include "translation_session.hpp"
#include "inference/translation.hpp"
#include "job.hpp"
#include "idle_model.hpp"
#include "playback_translation.hpp"
#include "subtitle_language.hpp"
#include <future>
#include <vector>

using namespace kt;

static void test_interrupt() {
    Job job;
    int calls = 0;
    {
        Job::OnCancel during(job, [&] { ++calls; });
        auto caller = std::async(std::launch::async, [&] { job.requestCancel(); });
        caller.get();
        job.requestCancel();
        require(calls == 1, "Repeated stop interrupted the same inference twice");
    }
    try {
        Job::OnCancel late(job, [&] { ++calls; });
        throw std::runtime_error("Entered cancelled inference");
    } catch (const Failure &error) {
        require(string(error.code) == "cancelled", "Unexpected early cancellation error");
    }
    job.cancel = false;
    { Job::OnCancel finished(job, [&] { ++calls; }); }
    job.requestCancel();
    require(calls == 1, "Called expired inference callback");
}

static void test_idle_model() {
    using namespace std::chrono_literals;
    IdleModel<int> slot;
    auto model = std::make_unique<int>(42);
    slot.put("gpu/a", model);
    require(!model, "idle slot did not take ownership");
    model = slot.take("gpu/a");
    require(model && *model == 42, "warm model not reused");
    slot.put("gpu/a", model);
    require(!slot.take("cpu/a") && !slot.take("gpu/a"), "previous device retained");
    model = std::make_unique<int>(43);
    slot.put("cpu/a", model);
    slot.configure(0ms);
    require(!slot.take("cpu/a"), "immediate unload ignored");
    model = std::make_unique<int>(44);
    slot.put("cpu/a", model);
    require(model && *model == 44, "current task lost its active model");
    slot.configure(10min);
    slot.put("cpu/a", model);
    slot.release();
    require(!slot.take("cpu/a"), "memory pressure ignored");

    struct Probe {
        std::promise<void> destroyed;
        ~Probe() { destroyed.set_value(); }
    };
    IdleModel<Probe> timer;
    auto probe = std::make_unique<Probe>();
    auto destroyed = probe->destroyed.get_future();
    timer.put("gpu/a", probe);
    timer.configure(30ms);
    require(destroyed.wait_for(2s) == std::future_status::ready, "expiry required a new request");
}

static void test_playback() {
    require(already_in_target("你好，世界！", "zh-CN"), "Chinese cue missed");
    require(already_in_target("How are you?", "en"), "English cue missed");
    require(already_in_target("明日は休み。", "ja"), "Japanese cue missed");
    require(!already_in_target("明日は休み。", "zh-CN"), "Japanese mistaken for Chinese");
    require(!already_in_target("大丈夫", "zh-CN", "<|ja|>"), "ASR hint ignored");
    require(!already_in_target("你好 Hello", "zh-CN"), "code switch skipped");
    require(already_in_target("123…", "en"), "numbers translated");
    std::vector<float> pcm(51200, 0.2f);
    std::fill(pcm.begin() + 30000, pcm.begin() + 35000, 0.0f);
    int split = quiet_boundary(pcm, 25600);
    require(split >= 31600 && split <= 33400, "cut inside spoken word");
    require(quiet_boundary(std::vector<float>(51200), 25600) == 25600, "silence shifted cut");
    J rows = J::array();
    for (int i = 0; i < 8; ++i)
        rows.push_back({{"start", i * 1000},
                        {"end", (i + 1) * 1000},
                        {"text", std::to_string(i)},
                        {"cached", i == 4 ? 1 : 0}});
    TranslationQueue queue(rows);
    require(queue.size() == 7, "cached cue requeued");
    require(queue.next(5250, 1) == std::vector<size_t>{5}, "playhead ignored");
    require(previous_lines(rows, 5, 3) == "2\n3\n4", "missing cached source in context");
    require(queue.next(1800, 1) == std::vector<size_t>{1}, "backward seek ignored");
    require(queue.next(4000, 4) == std::vector<size_t>({6, 7}), "upcoming cues not prioritized");
    require(queue.next(8000, 4) == std::vector<size_t>({0, 2, 3}) && queue.size() == 0, "backfill failed");
    rows[1]["end"] = 4700;
    TranslationQueue overlap(rows);
    require(overlap.next(4200, 1)[0] == 1, "overlapping active cue lost");
    TranslationQueue batch(rows);
    require(batch.next(4200, 3) == std::vector<size_t>({1, 5, 6}), "expired overlapping cues displaced upcoming lines");
    require(batch.next(1500, 1) == std::vector<size_t>{2}, "skipped cues lost after seek");
    require(previous_lines(rows, 2, 5).empty(), "overlapping speech used as context");
    rows[7]["start"] = 20000;
    require(previous_lines(rows, 7, 20).empty(), "scene gap ignored");
    require(previous_lines(rows, 3, 0).empty(), "context switch ignored");
}

// Optional integration check with real installed weights. Keep regular ctest offline.
static void check_model_prefix(const string &root, const string &id) {
    Job job;
    J q = {{"model", id}, {"translationBackend", "cpu"}, {"contextLines", 10},
           {"target", "zh-CN"}, {"style", "natural"}};
    string instruction;
    for (int i = 0; i < 10; ++i) instruction += "Keep each name and time unchanged. Translate only the current sentence. ";
    q["translationPrompt"] = instruction;
    auto run = [&](const string &source, const string &previous, int budget) {
        q["previous"] = previous;
        q["prefixCacheMiB"] = budget;
        string output;
        with_translator(root, q, job, [&](Translator fn) { output = fn(source); });
        require(!output.empty() && job.prefixBytes <= prefix_budget(q), "invalid prefill state");
        return output;
    };
    auto baseline = run("Thank you.", "Hello.", 0);
    auto full = job.prefilled;
    run("Good morning.", "", 64);
    require(job.reused == 0, "prefill before cache miss");
    auto hit = run("Thank you.", "Hello.", 64);
    require(hit == baseline && job.reused > 0 && job.reused <= max_prefix_tokens &&
            job.prefilled + job.reused == full, "cached prompt changed translation or token count");
    q["translationPrompt"] = instruction + " Preserve names.";
    run("Goodbye.", "", 64);
    require(job.reused == 0, "stale instruction reused");
    run("One more.", "", 1);
    require(job.reused == 0 && job.prefixBytes == 0, "oversize prefix retained");
    run("One more.", "", 0);
    require(job.reused == 0 && job.prefixBytes == 0, "disabled cache kept old state");
    release_translation();
    q["translationPrompt"] = "";
    q["prefixCacheMiB"] = 64;
    q["previous"] = "It is very late.\nI know.";
    const auto expected = run("Let's go.", q.at("previous"), 0);
    q["prefixCacheMiB"] = 64;
    size_t shared = 0, fixed = 0;
    with_translator(root, q, job, [&](Translator fn) {
        q["previous"] = "It is very late.";
        fn("I know.");
        q["previous"] = "It is very late.\nI know.";
        require(fn("Let's go.") == expected, "Context reuse changed the translation");
        shared = job.reused;
        q["previous"] = "We are home.";
        fn("Okay.");
        fixed = job.reused;
    });
    require(shared > fixed && fixed > 0, "Shared history did not reduce prefill");
    run("Okay.", "We are home.", 64);
    require(job.reused < shared, "Context leaked beyond the task");
    printf("Reused tokens: growing history %zu, changed history %zu, new task %zu\n",
           shared, fixed, size_t(job.reused));
    release_translation();
}

int main(int argc, char **argv) {
    if (argc == 3) check_model_prefix(argv[1], argv[2]);
    require(reusable_prefix({}, {}) == 0, "empty prefix");
    require(reusable_prefix({1, 2, 3}, {1, 2, 4, 5}) == 2, "merged token retained");
    require(reusable_prefix({1, 2}, {1, 2}) == 1, "must prefill final token");
    require(reusable_prefix({1}, {9, 1}) == 0, "mismatched template");
    std::vector<int32_t> longPrompt(1200, 1);
    require(reusable_prefix(longPrompt, longPrompt) == 256, "mobile prefix cap");
    require(prefix_budget(J::object()) == 64 * mib, "default prefix budget");
    require(prefix_budget({{"prefixCacheMiB", 1024}}) == 256 * mib, "prefix budget cap");
    require(prefix_budget({{"prefixCacheMiB", -1}}) == 0, "negative prefix budget");
    require(prefix_budget({{"prefixCacheMiB", 0}}) == 0, "cache disabled");
    require(prefix_budget({{"prefixCacheMiB", 16}}) == 16 * mib, "small prefix budget");
    test_playback();
    test_interrupt();
    test_idle_model();
    for (const string backend : {"vulkan", "opencl", "metal", "hexagon"}) {
        for (bool failLoad : {false, true}) {
            Job job;
            std::vector<string> opened;
            std::weak_ptr<int> accelerator;
            auto translate = translation_session(job, backend, [&](string device) -> Translator {
                opened.push_back(device);
                if (device == "cpu") {
                    require(accelerator.expired(), "accelerator retained during CPU load");
                    return [](const string &s) { return "cpu:" + s; };
                }
                if (failLoad)
                    throw std::runtime_error("load failed");
                auto handle = std::make_shared<int>(1);
                accelerator = handle;
                return [handle](const string &s) {
                    if (s == "2")
                        throw std::runtime_error("decode failed");
                    return "accelerated:" + s;
                };
            });
            require(translate("1") == (failLoad ? "cpu:1" : "accelerated:1"), "wrong initial device");
            require(translate("2") == "cpu:2" && translate("3") == "cpu:3", "retry lost the cue");
            require(job.cpuFallback && opened == std::vector<string>{backend, "cpu"}, "unexpected reload");
        }
    }
    for (const string reason : {"cancel", "input", "cpu"}) {
        Job job;
        int loads = 0;
        auto translate = translation_session(job, reason == "cpu" ? "cpu" : "metal", [&](string) -> Translator {
            ++loads;
            return [&](const string &) -> string {
                if (reason == "cancel")
                    job.cancel = true;
                if (reason == "input")
                    throw std::invalid_argument("too long");
                throw std::runtime_error("decode failed");
            };
        });
        bool failed = false;
        try {
            translate("cue");
        } catch (const std::exception &) {
            failed = true;
        }
        require(failed && loads == 1 && !job.cpuFallback, "unexpected retry");
    }
}
