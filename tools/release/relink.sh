#!/usr/bin/env bash
# Run inside the extracted archive with the APK as the only argument.
set -euo pipefail
ndk=${ANDROID_NDK_HOME:-${ANDROID_HOME:?}/ndk/28.2.13676358}
tools="$ndk/toolchains/llvm/prebuilt/$(uname -s | tr '[:upper:]' '[:lower:]')-x86_64/bin"
unzip -oq "${1:?Expected Kotolia arm64 APK}" 'lib/arm64-v8a/*.so'
"$tools/aarch64-linux-android24-clang++" -shared -nostdlib++ -Wl,--gc-sections \
    -Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384 -Wl,--no-undefined \
    -Wl,--version-script=exports.map -Wl,-soname,libkotolia_audio_jni.so \
    -o libkotolia_audio_jni.so jni.cpp.o -L. -Llib/arm64-v8a \
    -Wl,--start-group -lkotolia_core -lkotolia_audio -lkotolia_subtitles \
    -lavformat -lavcodec -lswresample -lavutil -Wl,--end-group \
    -lkotolia_remote -lllama -lggml -lggml-base -lsherpa-onnx-c-api -lonnxruntime -lc++_shared -llog -ldl -lm -lz
