#include "kotolia_audio.h"
#include <jni.h>
#include <array>

namespace {
struct Caller {
    JNIEnv *env;
    jobject thread;
    jmethodID interrupted;
};

int canceled(void *context) {
    const auto &caller = *static_cast<Caller *>(context);
    return caller.env->CallBooleanMethod(caller.thread, caller.interrupted);
}
} // namespace

extern "C" JNIEXPORT jfloatArray JNICALL Java_com_siulyn_kotolia_AudioCore_waveform(JNIEnv *env, jobject,
                                                                                    jint fd, jlong offset,
                                                                                    jlong length, jint format,
                                                                                    jobject thread) {
    if (!thread)
        return nullptr;
    auto cls = env->GetObjectClass(thread);
    if (!cls)
        return nullptr;
    Caller caller{env, thread, env->GetMethodID(cls, "isInterrupted", "()Z")};
    if (!caller.interrupted)
        return nullptr;
    std::array<float, 512> peaks{};
    int result = kt_audio_waveform(fd, offset, length, format, peaks.data(), peaks.size(), canceled, &caller);
    if (result != KT_AUDIO_EOF || env->ExceptionCheck())
        return nullptr;
    auto out = env->NewFloatArray(peaks.size());
    if (out)
        env->SetFloatArrayRegion(out, 0, peaks.size(), peaks.data());
    return out;
}

#include "kotolia_core.h"
#include <string>
#include <cstring>

extern "C" JNIEXPORT jbyteArray JNICALL Java_com_siulyn_kotolia_AudioCore_call(JNIEnv *env, jobject,
                                                                               jstring directory,
                                                                               jbyteArray data,
                                                                               jint fd, jlong offset, jlong length) {
    if (!directory || !data)
        return nullptr;
    try {
        std::string request(env->GetArrayLength(data), '\0');
        env->GetByteArrayRegion(data, 0, request.size(), reinterpret_cast<jbyte *>(request.data()));
        if (env->ExceptionCheck())
            return nullptr;
        auto root = env->GetStringUTFChars(directory, nullptr);
        if (!root)
            return nullptr;
        char *reply = kt_call_media(root, request.c_str(), fd, offset, length);
        env->ReleaseStringUTFChars(directory, root);
        if (!reply)
            return nullptr;
        auto count = std::strlen(reply);
        auto out = env->NewByteArray(count);
        if (out)
            env->SetByteArrayRegion(out, 0, count, reinterpret_cast<jbyte *>(reply));
        kt_free(reply);
        return out;
    } catch (...) {
        return nullptr;
    }
}

extern "C" JNIEXPORT jint JNICALL Java_com_siulyn_kotolia_AudioCore_push(JNIEnv *env, jobject,
                                                                         jstring session, jbyteArray data,
                                                                         jint n) {
    if (!session || !data || n < 0 || n > env->GetArrayLength(data))
        return -1;
    auto name = env->GetStringUTFChars(session, nullptr);
    if (!name)
        return -1;
    auto bytes = n ? env->GetByteArrayElements(data, nullptr) : nullptr;
    int status = kt_stream_push(name, reinterpret_cast<uint8_t *>(bytes), n);
    if (bytes)
        env->ReleaseByteArrayElements(data, bytes, JNI_ABORT);
    env->ReleaseStringUTFChars(session, name);
    return status;
}

#include "kotolia_remote.h"
extern "C" JNIEXPORT jbyteArray JNICALL Java_com_siulyn_kotolia_AudioCore_remote(
    JNIEnv *env, jobject, jbyteArray data, jbyteArray output) {
    if (!data) return nullptr;
    try {
        std::string request(env->GetArrayLength(data), '\0');
        env->GetByteArrayRegion(data, 0, request.size(), reinterpret_cast<jbyte *>(request.data()));
        if (env->ExceptionCheck()) return nullptr;
        const int size = output ? env->GetArrayLength(output) : 0;
        if (size > 1048576) return nullptr;
        std::string buffer(size, '\0');
        char *reply = kt_remote_call(request.c_str(), buffer.data(), size);
        if (!reply) return nullptr;
        if (size) env->SetByteArrayRegion(output, 0, size, reinterpret_cast<jbyte *>(buffer.data()));
        auto count = std::strlen(reply);
        auto result = env->NewByteArray(count);
        if (result) env->SetByteArrayRegion(result, 0, count, reinterpret_cast<jbyte *>(reply));
        kt_free(reply);
        return result;
    } catch (...) {
        return nullptr;
    }
}
