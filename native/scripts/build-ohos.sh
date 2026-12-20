#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/../.." && pwd)
native="$root/native"
harmony="$root/harmonyos"
build="$native/build"
deps="$build/deps"
ohos="$build/ohos"

dev=${DEVECO_HOME:-"/c/Program Files/Huawei/DevEco Studio"}
sdk="$dev/sdk/default/openharmony/native"
cmake="$sdk/build-tools/cmake/bin/cmake.exe"
ninja="$sdk/build-tools/cmake/bin/ninja.exe"
toolchain="$sdk/build/cmake/ohos.toolchain.cmake"

case "$(uname -s)" in
    MINGW*|MSYS*) ;;
    *) echo "build-ohos.sh currently supports Windows MSYS2" >&2; exit 2 ;;
esac

for abi in arm64-v8a x86_64; do
    case "$abi" in
        arm64-v8a) short=arm64 ;;
        x86_64) short=x86_64 ;;
    esac
    ffmpeg="$ohos/ffmpeg-$short/prefix"
    llama="$ohos/llama-$short"
    sherpa="$deps/sherpa-ohos-$short"
    if [[ ! -f "$ffmpeg/lib/libavcodec.a" ]]; then
        echo "Missing $ffmpeg/lib/libavcodec.a; run the FFmpeg OHOS build first." >&2
        exit 1
    fi
    if [[ ! -f "$llama/src/libllama.a" ]]; then
        echo "Missing $llama/src/libllama.a; build llama.cpp for OHOS first." >&2
        exit 1
    fi

    out="$ohos/core-$short"
    "$cmake" -S "$native" -B "$out" -G Ninja \
        "-DCMAKE_MAKE_PROGRAM=$ninja" \
        "-DCMAKE_TOOLCHAIN_FILE=$toolchain" \
        "-DOHOS_ARCH=$abi" \
        "-DOHOS_STL=c++_shared" \
        "-DCMAKE_BUILD_TYPE=Release" \
        "-DBUILD_TESTING=OFF" \
        "-DKOTOLIA_FFMPEG_ROOT=$ffmpeg" \
        "-DKOTOLIA_LLAMA_ROOT=$llama" \
        "-DKOTOLIA_SHERPA_ROOT=$sherpa"
    "$cmake" --build "$out" --target kotolia_core --parallel 8

    mkdir -p "$harmony/entry/libs/$abi"
    cp "$out/libkotolia_core.so" "$harmony/entry/libs/$abi/"
    cp "$sherpa/lib/libsherpa-onnx-c-api.so" "$harmony/entry/libs/$abi/"
    cp "$sherpa/lib/libonnxruntime.so" "$harmony/entry/libs/$abi/"
    echo "Prepared $harmony/entry/libs/$abi"
done

cd "$harmony"
if command -v devecocli >/dev/null 2>&1; then
    devecocli build
fi
