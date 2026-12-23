#include "napi/native_api.h"
#include "kotolia_core.h"
#include "kotolia_audio.h"
#ifdef KOTOLIA_HAS_REMOTE
#include "kotolia_remote.h"
#endif
#include <string>
#include <cstring>
#include <memory>

namespace {

// Deleter for kt_free
struct KtResultDeleter {
    void operator()(char *ptr) const {
        if (ptr) kt_free(ptr);
    }
};

using KtResultPtr = std::unique_ptr<char, KtResultDeleter>;

// Thread-safe napi env reference for async work
struct CallContext {
    std::string appSupport;
    std::string request;
    int fd = -1;
    int64_t offset = 0;
    int64_t length = 0;
    std::string result;
    bool success = false;
};

napi_value CreateString(napi_env env, const std::string &str) {
    napi_value value;
    napi_create_string_utf8(env, str.c_str(), str.size(), &value);
    return value;
}

napi_value CreateError(napi_env env, const std::string &message) {
    napi_value error;
    napi_create_string_utf8(env, message.c_str(), message.size(), &error);
    return error;
}

} // namespace

struct AsyncCallData {
    napi_async_work work = nullptr;
    napi_deferred deferred = nullptr;
    std::string appSupport;
    std::string request;
    char *reply = nullptr;
};

static void ExecuteCall(napi_env env, void *data) {
    (void)env;
    auto *call = static_cast<AsyncCallData *>(data);
    call->reply = kt_call(call->appSupport.c_str(), call->request.c_str());
}

static void CompleteCall(napi_env env, napi_status status, void *data) {
    auto *call = static_cast<AsyncCallData *>(data);
    if (status == napi_ok && call->reply != nullptr) {
        napi_value result = CreateString(env, std::string(call->reply));
        napi_resolve_deferred(env, call->deferred, result);
    } else {
        napi_value message;
        napi_create_string_utf8(env, "Native core call failed", NAPI_AUTO_LENGTH, &message);
        napi_value error;
        napi_create_error(env, nullptr, message, &error);
        napi_reject_deferred(env, call->deferred, error);
    }
    if (call->reply != nullptr) {
        kt_free(call->reply);
    }
    napi_delete_async_work(env, call->work);
    delete call;
}

// ktCallAsync(appSupport: string, request: string): Promise<string>
static napi_value KtCallAsync(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc < 2) {
        napi_throw_type_error(env, nullptr, "Expected 2 arguments: appSupport, request");
        return nullptr;
    }

    size_t len1 = 0, len2 = 0;
    napi_get_value_string_utf8(env, args[0], nullptr, 0, &len1);
    std::string appSupport(len1, '\0');
    napi_get_value_string_utf8(env, args[0], appSupport.data(), len1 + 1, &len1);

    napi_get_value_string_utf8(env, args[1], nullptr, 0, &len2);
    std::string request(len2, '\0');
    napi_get_value_string_utf8(env, args[1], request.data(), len2 + 1, &len2);

    auto *call = new AsyncCallData();
    call->appSupport = std::move(appSupport);
    call->request = std::move(request);

    napi_value promise;
    napi_create_promise(env, &call->deferred, &promise);
    napi_value name;
    napi_create_string_utf8(env, "kotoliaCall", NAPI_AUTO_LENGTH, &name);
    napi_create_async_work(env, nullptr, name, ExecuteCall, CompleteCall, call, &call->work);
    napi_queue_async_work(env, call->work);
    return promise;
}

// kt_call(appSupport: string, request: string): string
static napi_value KtCall(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc < 2) {
        napi_throw_type_error(env, nullptr, "Expected 2 arguments: appSupport, request");
        return nullptr;
    }

    size_t len1 = 0, len2 = 0;
    napi_get_value_string_utf8(env, args[0], nullptr, 0, &len1);
    std::string appSupport(len1, '\0');
    napi_get_value_string_utf8(env, args[0], appSupport.data(), len1 + 1, &len1);

    napi_get_value_string_utf8(env, args[1], nullptr, 0, &len2);
    std::string request(len2, '\0');
    napi_get_value_string_utf8(env, args[1], request.data(), len2 + 1, &len2);

    char *reply = kt_call(appSupport.c_str(), request.c_str());
    if (!reply) {
        return CreateString(env, "");
    }
    KtResultPtr ptr(reply);
    return CreateString(env, std::string(ptr.get()));
}

// kt_call_media(appSupport: string, request: string, fd: number, offset: number, length: number): string
static napi_value KtCallMedia(napi_env env, napi_callback_info info) {
    size_t argc = 5;
    napi_value args[5];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc < 5) {
        napi_throw_type_error(env, nullptr, "Expected 5 arguments");
        return nullptr;
    }

    size_t len1 = 0, len2 = 0;
    napi_get_value_string_utf8(env, args[0], nullptr, 0, &len1);
    std::string appSupport(len1, '\0');
    napi_get_value_string_utf8(env, args[0], appSupport.data(), len1 + 1, &len1);

    napi_get_value_string_utf8(env, args[1], nullptr, 0, &len2);
    std::string request(len2, '\0');
    napi_get_value_string_utf8(env, args[1], request.data(), len2 + 1, &len2);

    int32_t fd = -1;
    int64_t offset = 0, length = 0;
    napi_get_value_int32(env, args[2], &fd);
    napi_get_value_int64(env, args[3], &offset);
    napi_get_value_int64(env, args[4], &length);

    char *reply = kt_call_media(appSupport.c_str(), request.c_str(), fd, offset, length);
    if (!reply) {
        return CreateString(env, "");
    }
    KtResultPtr ptr(reply);
    return CreateString(env, std::string(ptr.get()));
}

// kt_stream_push(session: string, bytes: ArrayBuffer, count: number): number
static napi_value KtStreamPush(napi_env env, napi_callback_info info) {
    size_t argc = 3;
    napi_value args[3];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc < 3) {
        napi_throw_type_error(env, nullptr, "Expected 3 arguments");
        return nullptr;
    }

    size_t sessionLen = 0;
    napi_get_value_string_utf8(env, args[0], nullptr, 0, &sessionLen);
    std::string session(sessionLen, '\0');
    napi_get_value_string_utf8(env, args[0], session.data(), sessionLen + 1, &sessionLen);

    void *data = nullptr;
    size_t byteLength = 0;
    napi_get_arraybuffer_info(env, args[1], &data, &byteLength);

    int32_t count = 0;
    napi_get_value_int32(env, args[2], &count);
    if (count < 0 || static_cast<size_t>(count) > byteLength) {
        napi_throw_range_error(env, nullptr, "count out of range");
        return nullptr;
    }

    int result = kt_stream_push(session.c_str(),
                                static_cast<const unsigned char *>(data), count);
    napi_value ret;
    napi_create_int32(env, result, &ret);
    return ret;
}

// kt_audio_waveform(fd: number, offset: number, length: number, format: number): Float32Array
static napi_value KtAudioWaveform(napi_env env, napi_callback_info info) {
    size_t argc = 4;
    napi_value args[4];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc < 4) {
        napi_throw_type_error(env, nullptr, "Expected 4 arguments");
        return nullptr;
    }

    int32_t fd = -1, format = 0;
    int64_t offset = 0, length = 0;
    napi_get_value_int32(env, args[0], &fd);
    napi_get_value_int64(env, args[1], &offset);
    napi_get_value_int64(env, args[2], &length);
    napi_get_value_int32(env, args[3], &format);

    constexpr size_t kPeakCount = 512;
    float peaks[kPeakCount] = {};

    int result = kt_audio_waveform(fd, offset, length, format, peaks, kPeakCount,
                                    nullptr, nullptr);
    if (result != 0) {
        napi_throw_error(env, nullptr, "Audio waveform extraction failed");
        return nullptr;
    }

    void *outData = nullptr;
    napi_value arrayBuffer;
    napi_create_arraybuffer(env, kPeakCount * sizeof(float), &outData, &arrayBuffer);
    std::memcpy(outData, peaks, kPeakCount * sizeof(float));

    napi_value float32Array;
    napi_create_typedarray(env, napi_float32_array, kPeakCount, arrayBuffer, 0, &float32Array);
    return float32Array;
}

// ktRemote(request: ArrayBuffer, output?: ArrayBuffer): string
static napi_value KtRemote(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2] = { nullptr, nullptr };
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc < 1) {
        napi_throw_type_error(env, nullptr, "Expected request ArrayBuffer");
        return nullptr;
    }
    void *requestData = nullptr;
    size_t requestLength = 0;
    napi_get_arraybuffer_info(env, args[0], &requestData, &requestLength);
    if (requestData == nullptr) {
        napi_throw_type_error(env, nullptr, "request must be an ArrayBuffer");
        return nullptr;
    }
    void *outputData = nullptr;
    size_t outputLength = 0;
    if (argc > 1 && args[1] != nullptr) {
        napi_get_arraybuffer_info(env, args[1], &outputData, &outputLength);
    }
    if (outputLength > 1048576u) {
        napi_throw_range_error(env, nullptr, "output buffer too large");
        return nullptr;
    }
#ifdef KOTOLIA_HAS_REMOTE
    std::string request(static_cast<const char *>(requestData), requestLength);
    char *reply = kt_remote_call(request.c_str(), outputData, static_cast<int>(outputLength));
    if (reply == nullptr) {
        return CreateString(env, "{\"error\":\"failed\"}");
    }
    KtResultPtr ptr(reply);
    return CreateString(env, std::string(ptr.get()));
#else
    return CreateString(env, "{\"error\":\"unsupported\",\"detail\":\"remote adapter not linked\"}");
#endif
}

EXTERN_C_START
static napi_value Init(napi_env env, napi_value exports) {
    napi_property_descriptor descriptors[] = {
        { "ktCall", nullptr, KtCall, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "ktCallAsync", nullptr, KtCallAsync, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "ktCallMedia", nullptr, KtCallMedia, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "ktStreamPush", nullptr, KtStreamPush, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "ktAudioWaveform", nullptr, KtAudioWaveform, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "ktRemote", nullptr, KtRemote, nullptr, nullptr, nullptr, napi_default, nullptr },
    };
    napi_define_properties(env, exports, sizeof(descriptors) / sizeof(descriptors[0]), descriptors);
    return exports;
}
EXTERN_C_END

static napi_module kotoliaModule = {
    .nm_version = 1,
    .nm_flags = 0,
    .nm_filename = nullptr,
    .nm_register_func = Init,
    .nm_modname = "kotolia",
    .nm_priv = nullptr,
    .reserved = { 0 },
};

extern "C" __attribute__((constructor)) void RegisterKotoliaModule(void) {
    napi_module_register(&kotoliaModule);
}