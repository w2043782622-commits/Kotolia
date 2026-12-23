#!/usr/bin/env bash
# Bundle the exact FFmpeg source and link inputs, never the whole build directory.
set -euo pipefail
source native/scripts/ffmpeg.lock
out=${1:?Expected destination archive}
base=native/build/android-arm64-v8a
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
ndk=${ANDROID_NDK_HOME:-${ANDROID_HOME:?}/ndk/28.2.13676358}
tools="$ndk/toolchains/llvm/prebuilt/$(uname -s | tr '[:upper:]' '[:lower:]')-x86_64/bin"
cp "$base"/core/libkotolia_{core,audio,subtitles}.a \
    "$base"/core/CMakeFiles/kotolia_audio_jni.dir/android/jni.cpp.o \
    "$base"/ffmpeg/lib/lib{avcodec,avformat,avutil,swresample}.a \
    native/android/exports.map tools/release/relink.sh \
    "native/build/downloads/ffmpeg-$FFMPEG_VERSION.tar.xz" native/scripts/{build.sh,ffmpeg.lock,remote.sh} \
    LICENSE NOTICE "$tmp/"
cp -R native/licenses "$tmp/"
mv "$tmp/licenses/RELINK.md" "$tmp/"
cp native/build/deps/onnxruntime-1.22.0/LICENSE "$tmp/licenses/onnxruntime.txt"
cp native/build/deps/onnxruntime-1.22.0/ThirdPartyNotices.txt "$tmp/licenses/"
cp native/build/deps/snap-b13171/LICENSE "$tmp/licenses/snapdragon.txt"
"$tools/llvm-strip" --strip-debug "$tmp"/*.a "$tmp"/*.o
COPYFILE_DISABLE=1 tar -czf "$out" -C "$tmp" .
