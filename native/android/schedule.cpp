#include "kotolia_schedule.h"
#include <jni.h>
#include <memory>
#include <new>

namespace {
// The desktop and Android JNI headers use different 64-bit integer typedefs.
std::unique_ptr<int64_t[]> times(JNIEnv *env, jlongArray values, jsize count) {
    auto result = std::unique_ptr<int64_t[]>(new (std::nothrow) int64_t[count]);
    if (!result) {
        env->ThrowNew(env->FindClass("java/lang/OutOfMemoryError"), "Caption schedule");
        return nullptr;
    }
    auto data = env->GetLongArrayElements(values, nullptr);
    if (!data) return nullptr;
    for (jsize i = 0; i < count; ++i) result[i] = data[i];
    env->ReleaseLongArrayElements(values, data, JNI_ABORT);
    return result;
}
} // namespace

// The Kotlin owner confines its handle to one VOD task and closes it in use {}.
extern "C" JNIEXPORT jlong JNICALL Java_com_siulyn_kotolia_AudioCore_createSchedule(
    JNIEnv *env, jobject, jlongArray boundaries) {
    const auto length = env->GetArrayLength(boundaries);
    if (!length || length % 2) return 0;
    auto values = times(env, boundaries, length);
    return reinterpret_cast<jlong>(kt_schedule_create(values.get(), length / 2));
}

extern "C" JNIEXPORT void JNICALL Java_com_siulyn_kotolia_AudioCore_destroySchedule(
    JNIEnv *, jobject, jlong handle) {
    kt_schedule_destroy(reinterpret_cast<kt_schedule *>(handle));
}

extern "C" JNIEXPORT void JNICALL Java_com_siulyn_kotolia_AudioCore_pickWindow(
    JNIEnv *env, jobject, jlong handle, jlong position, jboolean interrupted, jlongArray result) {
    const auto choice = kt_schedule_pick(reinterpret_cast<kt_schedule *>(handle), position, interrupted);
    const jlong values[] = {choice.index, choice.defer_past, choice.next_end};
    env->SetLongArrayRegion(result, 0, 3, values);
}

extern "C" JNIEXPORT jint JNICALL Java_com_siulyn_kotolia_AudioCore_commitWindow(
    JNIEnv *env, jobject, jlong handle, jint index, jboolean deferred, jlongArray anchors) {
    const auto length = env->GetArrayLength(anchors);
    auto values = length ? times(env, anchors, length) : nullptr;
    if (length && !values) return 0;
    return kt_schedule_commit(reinterpret_cast<kt_schedule *>(handle), index, deferred, values.get(), length);
}
