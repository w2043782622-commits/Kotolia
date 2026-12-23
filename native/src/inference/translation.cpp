#include "resources.hpp"
#include "models/catalog.hpp"
#include "translation.hpp"
#include "job.hpp"
#include "playback_translation.hpp"
#ifdef KT_LLAMA
#include "translation_tokens.hpp"
#include "translation_session.hpp"
#include "idle_model.hpp"
#ifdef KT_ANDROID_ACCEL
#include <dlfcn.h>
#include <android/log.h>
#endif
#ifdef KT_METAL
#include "ggml-metal.h"
#endif
#endif
#include <array>
#include <fstream>
#include <algorithm>
#include <cmath>
#include <functional>
#include <memory>
#include <mutex>

namespace kt {
#ifdef KT_LLAMA
#ifdef KT_ANDROID_ACCEL
// Qualcomm's prebuilt libraries export named registration functions and must
// stay loaded while ggml holds their device objects.
static ggml_backend_reg_t snapdragon_backend(const char *library, const char *symbol) {
    auto handle = dlopen(library, RTLD_NOW | RTLD_LOCAL);
    if (!handle) return nullptr;
    auto init = reinterpret_cast<ggml_backend_reg_t (*)()>(dlsym(handle, symbol));
    auto reg = init ? init() : nullptr;
    if (reg) ggml_backend_register(reg);
    return reg;
}
#endif

static ggml_backend_dev_t translation_device(const string &root, const string &backend) {
    if (backend == "cpu")
        return nullptr;
    ggml_backend_reg_t reg = nullptr;
#ifdef KT_METAL
    if (backend == "metal")
        reg = ggml_backend_metal_reg();
#elif defined(KT_ANDROID_ACCEL)
    if (backend == "vulkan") {
        static auto vk = ggml_backend_load("libggml-vulkan.so");
        reg = vk;
    } else if (backend == "opencl") {
        static auto cl = snapdragon_backend("libggml-opencl.so", "ggml_backend_opencl_reg");
        reg = cl;
    } else if (backend == "hexagon") {
        static auto hex = [&]() -> ggml_backend_reg_t {
            string dir = root + "/htp-b13171";
            if (setenv("GGML_HEXAGON_LIBHTP_DIR", dir.c_str(), 1) != 0)
                return nullptr;
            // Preserve activation precision for short translation prompts.
            setenv("GGML_HEXAGON_MM_SELECT", "2", 1);
            setenv("GGML_HEXAGON_OPLOWER", "0", 1);
            return snapdragon_backend("libggml-hexagon.so", "ggml_backend_hexagon_reg");
        }();
        reg = hex;
    }
#endif
    (void)root;
    require(reg && ggml_backend_reg_dev_count(reg) > 0, "Translation accelerator unavailable");
    auto device = ggml_backend_reg_dev_get(reg, 0);
    require(device != nullptr, "Translation accelerator not found");
    return device;
}

using Inputs = std::vector<CueInput>;
using BatchTranslator = std::function<Lines(const Inputs &)>;

static IdleModel<TranslationState> &idle_translation() {
    static IdleModel<TranslationState> slot;
    return slot;
}

void set_translation_idle(int minutes) {
    require(minutes >= 0 && minutes <= 60, "Invalid model timeout");
    idle_translation().configure(std::chrono::minutes(minutes));
}

void release_translation() {
    idle_translation().release();
}

static void prepare_translation(TranslationState &state, const string &root, const string &file,
                                const string &backend, int width, Job &job) {
    if (!state.model) {
        auto params = llama_model_default_params();
        ggml_backend_dev_t devices[] = {translation_device(root, backend), nullptr};
        params.devices = devices[0] ? devices : nullptr;
        params.n_gpu_layers = devices[0] ? -1 : 0;
        params.progress_callback = [](float, void *p) { return !static_cast<Job *>(p)->cancel.load(); };
        params.progress_callback_user_data = &job;
        state.model = own(llama_model_load_from_file(file.c_str(), params), llama_model_free);
        require(state.model != nullptr, "Unable to load translation model");
    }
    if (!state.context || llama_n_seq_max(state.context.get()) != unsigned(width)) {
        state.prefix = {};
        state.snapshotUnavailable = false;
        state.context.reset();
        auto cp = llama_context_default_params();
        cp.n_ctx = 2048;
        cp.n_batch = 512;
        // Hy-MT3 on Adreno can repeat prompt text across small microbatch boundaries.
        cp.n_ubatch = backend == "opencl" && file.find("/hy-mt3-") != string::npos ? 512 : 128;
        cp.n_seq_max = width;
        cp.kv_unified = width > 1;
        // We sample one token per sequence, never logits for the entire prompt.
        cp.n_outputs_max = width;
        cp.n_outputs_max_per_seq = 1;
        cp.n_threads = cp.n_threads_batch = backend == "cpu" ? 3 : 1;
        cp.offload_kqv = cp.op_offload = backend != "cpu";
        state.context = own(llama_init_from_model(state.model.get(), cp), llama_free);
        require(state.context != nullptr, "Unable to create translation context");
#ifdef KT_ANDROID_ACCEL
        // The DSP library installs its own shutdown hooks when a context opens.
        // Release idle buffers before those hooks tear down the RPC session.
        if (backend == "hexagon") {
            static std::once_flag cleanup;
            std::call_once(cleanup, [] { std::atexit(release_translation); });
        }
#endif
    }
    llama_set_abort_callback(
        state.context.get(), [](void *p) { return static_cast<Job *>(p)->cancel.load(); }, &job);
}

static void with_batches(const string &root, const J &q, Job &job, int width,
                         const std::function<void(BatchTranslator)> &run) {
    static std::once_flag init;
    std::call_once(init, [] {
#ifdef KT_ANDROID_ACCEL
        llama_log_set(
            [](ggml_log_level, const char *message, void *) {
                // Do not send prompt or token traces to logcat.
                if (strstr(message, "offloaded ") || strstr(message, "using device "))
                    __android_log_write(ANDROID_LOG_INFO, "KotoliaMT", message);
            },
            nullptr);
        require(ggml_backend_load("libggml-cpu.so") != nullptr, "Unable to load CPU translation backend", "cpu_backend_unavailable");
#endif
        llama_backend_init();
    });
    auto id = str(q, "model");
    auto file = folder(root, id, "translation") + model(id)["artifacts"][0]["requiredFiles"][0].get<string>();
    if (q.contains("idleMinutes"))
        set_translation_idle(q.at("idleMinutes").get<int>());
    std::unique_ptr<TranslationState> state;
    auto create = [&](const string &backend) -> BatchTranslator {
        state.reset();
        const int slots = backend == "hexagon" ? width : 1;
        return [&, backend, slots](const Inputs &lines) {
            job.check();
            require(backend == "cpu" || !q.value("acceleratorUnavailable", false), "Acceleration library unavailable");
            auto key = backend + ":" + file;
            if (!state)
                state = idle_translation().take(key);
            if (!state)
                state = std::make_unique<TranslationState>();
            prepare_translation(*state, root, file, backend, slots, job);
            const auto budget = prefix_budget(q);
            if (state->budget != budget) {
                state->prefix = {};
                state->snapshotUnavailable = false;
                state->budget = budget;
            }
            Lines results;
            std::vector<EncodedLine> group;
            int size = 0;
            auto flush = [&] {
                if (group.empty())
                    return;
                auto out = decode_lines(*state, group, job);
                results.insert(results.end(), out.begin(), out.end());
                group.clear();
                size = 0;
            };
            for (auto &line : lines) {
                auto encoded = encode_line(state->model.get(), q, line);
                if (int(group.size()) == slots || size + int(encoded.tokens.size()) > 512)
                    flush();
                size += int(encoded.tokens.size());
                group.push_back(std::move(encoded));
            }
            flush();
            llama_set_abort_callback(state->context.get(), nullptr, nullptr);
            idle_translation().put(key, state);
            return results;
        };
    };
    // A long playback job can return the model to the idle slot between
    // windows. Strip history on every exit, including cancellation and errors.
    struct FinishTask {
        ~FinishTask() {
            idle_translation().finishTask([](TranslationState &s) {
                auto &prefix = s.prefix;
                if (prefix.tokens.size() <= prefix.instructions) return;
                auto memory = llama_get_memory(s.context.get());
                if (llama_memory_seq_rm(memory, 0, llama_pos(prefix.instructions), -1)) {
                    prefix.tokens.resize(prefix.instructions);
                    prefix.bytes = llama_state_seq_get_size(s.context.get(), 0);
                } else {
                    llama_memory_clear(memory, true);
                    prefix = {};
                }
            });
        }
    } finish;
    run(translation_session<Inputs, Lines>(job, q.value("translationBackend", "cpu"), create));
}

void with_translator(const string &root, const J &q, Job &job, std::function<void(Translator)> run) {
    with_batches(root, q, job, 1, [&](BatchTranslator batch) {
        run([&](const string &text) { return batch({{text, str(q, "previous")}}).at(0); });
    });
}

void translate(const string &root, const J &rows, const J &q, Job &job, Publish publish) {
    TranslationQueue queue(rows);
    const size_t total = queue.size();
    if (!total)
        return;
    const int context = q.value("contextLines", 0);
    // OpenCL on Adreno 830 aborts on parallel Q6_K matmul. Enable parallel
    // sequences only for the measured 0.8B Hexagon path and full groups.
    const int width =
        str(q, "translationBackend") == "hexagon" && str(q, "model") == "qwen3.5-0.8b-q4_k_m" && total >= 5 ? 4
                                                                                                            : 1;
    with_batches(root, q, job, width, [&](BatchTranslator batch) {
        size_t done = 0;
        int64_t last = -1;
        while (queue.size()) {
            auto position = job.playhead.load();
            bool jump = !done || position < last || position - last > 1500;
            last = position;
            auto indices = queue.next(position, jump || job.cpuFallback ? 1 : width);
            Inputs lines;
            for (auto i : indices)
                lines.push_back({str(rows[i], "text"), previous_lines(rows, i, context)});
            auto outputs = batch(lines);
            for (size_t i = 0; i < outputs.size(); ++i) {
                job.check();
                publish({{"id", rows[indices[i]].at("id")}, {"translation", outputs[i]}});
                job.percent = int(++done * 100 / total);
            }
        }
    });
}
#else
void set_translation_idle(int) {}
void release_translation() {}
void with_translator(const string &, const J &, Job &, std::function<void(Translator)>) {
    throw std::runtime_error("Translation requires a 64-bit device");
}
void translate(const string &, const J &, const J &, Job &, Publish) {
    throw std::runtime_error("Translation requires a 64-bit device");
}
#endif
} // namespace kt
