#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/scripts/ffmpeg.lock"
target=${1:-host}
jobs=${KOTOLIA_JOBS:-4}
arch_flag=()
cmake_flags=()
case "$target" in
    host)
        arch=$(uname -m)
        cc=${CC:-cc}
        ar=ar
        ranlib=ranlib
        platform_flags=()
        ;;
    android-arm64-v8a|android-armeabi-v7a|android-x86_64)
        abi=${target#android-}
        ndk=${ANDROID_NDK_HOME:-${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}/ndk/28.2.13676358}
        case "$(uname -s)" in
            Darwin) tag=darwin-x86_64 ;;
            Linux) tag=linux-x86_64 ;;
            *) echo "Android cross-build requires macOS or Linux" >&2; exit 2 ;;
        esac
        tools="$ndk/toolchains/llvm/prebuilt/$tag/bin"
        case "$abi" in
            arm64-v8a) arch=aarch64; triple=aarch64-linux-android ;;
            armeabi-v7a) arch=arm; triple=armv7a-linux-androideabi; arch_flag=(--cpu=armv7-a) ;;
            x86_64) arch=x86_64; triple=x86_64-linux-android ;;
        esac
        cc="$tools/${triple}24-clang"
        ar="$tools/llvm-ar"
        ranlib="$tools/llvm-ranlib"
        platform_flags=(--enable-cross-compile --target-os=android)
        stl=c++_static
        if [[ "$abi" == arm64-v8a ]]; then stl=c++_shared; fi
        cmake_flags=(-DCMAKE_TOOLCHAIN_FILE="$ndk/build/cmake/android.toolchain.cmake"
            -DANDROID_ABI="$abi" -DANDROID_PLATFORM=android-24 -DANDROID_STL="$stl")
        ;;
    ios-device|ios-simulator|ios-simulator-x86_64)
        sdk=iphoneos
        arch=arm64
        triple=arm64-apple-ios16.4
        if [[ "$target" != ios-device ]]; then
            sdk=iphonesimulator
            [[ "$target" == ios-simulator ]] || arch=x86_64
            triple="$arch-apple-ios16.4-simulator"
        fi
        sysroot=$(xcrun --sdk "$sdk" --show-sdk-path)
        cc=$(xcrun --sdk "$sdk" --find clang)
        ar=$(xcrun --sdk "$sdk" --find ar)
        ranlib=$(xcrun --sdk "$sdk" --find ranlib)
        platform_flags=(--enable-cross-compile --target-os=darwin --sysroot="$sysroot"
            --extra-cflags="-target $triple" --extra-ldflags="-target $triple")
        cmake_flags=(-DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT="$sdk"
            -DCMAKE_OSX_ARCHITECTURES="$arch" -DCMAKE_OSX_DEPLOYMENT_TARGET=16.4)
        ;;
    *)
        echo "Usage: $0 [host|android-{arm64-v8a,armeabi-v7a,x86_64}|ios-device|ios-simulator|ios-simulator-x86_64]" >&2
        exit 2
        ;;
esac
case "$arch" in
    arm64) ffmpeg_arch=aarch64 ;;
    x86_64|i?86) ffmpeg_arch=$arch; arch_flag+=(--disable-x86asm) ;;
    *) ffmpeg_arch=$arch ;;
esac

downloads="$root/build/downloads"
out="$root/build/$target"
archive="$downloads/ffmpeg-$FFMPEG_VERSION.tar.xz"
mkdir -p "$downloads" "$out"
check_hash() {
    printf '%s  %s\n' "$FFMPEG_SHA256" "$1" | shasum -a 256 -c -
}
if [[ ! -f "$archive" ]]; then
    partial=$(mktemp "$downloads/ffmpeg.XXXXXX")
    trap 'rm -f "$partial"' EXIT
    curl --fail --location --retry 3 --max-time 180 "$FFMPEG_URL" -o "$partial"
    check_hash "$partial"
    mv -f "$partial" "$archive"
    trap - EXIT
fi
check_hash "$archive"

prefix="$out/ffmpeg"
flags=(
    --prefix="$prefix" --arch="$ffmpeg_arch" --cc="$cc" --ar="$ar" --ranlib="$ranlib"
    --disable-everything --disable-autodetect --disable-network --disable-protocols
    --disable-programs --disable-doc --disable-avdevice --disable-avfilter
    --disable-swscale --disable-debug --disable-shared --enable-static --enable-pic
    --disable-gpl --disable-version3 --disable-nonfree
    --enable-avformat --enable-avcodec --enable-avutil --enable-swresample
    --enable-demuxer=mov,matroska,flv,mpegts
    --enable-muxer=mp4 --enable-bsf=aac_adtstoasc
    --enable-zlib --enable-encoder=png
    --enable-decoder=pgssub,dvdsub,dvbsub,aac,aac_latm,opus,vorbis,mp3,flac,ac3,eac3
    --enable-parser=aac,aac_latm,opus,vorbis,mpegaudio,flac,ac3,h264,hevc
)
# bash 3.2 with nounset needs a guarded expansion for empty arrays.
flags+=(${arch_flag[@]+"${arch_flag[@]}"} ${platform_flags[@]+"${platform_flags[@]}"})
stamp="$out/ffmpeg-config.txt"
candidate=$(mktemp "$out/config.XXXXXX")
trap 'rm -f "$candidate"' EXIT
printf '%s\n' "$FFMPEG_SHA256" "${flags[@]}" > "$candidate"
if [[ ! -f "$prefix/lib/libavformat.a" || ! -f "$stamp" ]] || ! cmp -s "$candidate" "$stamp"; then
    src="$out/ffmpeg-$FFMPEG_VERSION"
    rm -rf "$src" "$out/ffmpeg-build" "$prefix"
    mkdir -p "$out/ffmpeg-build"
    tar -xf "$archive" -C "$out"
    (
        cd "$out/ffmpeg-build" &&
        "$src/configure" "${flags[@]}" &&
        make -j "$jobs" &&
        make install
    ) > "$out/ffmpeg-build.log" 2>&1 || {
        tail -60 "$out/ffmpeg-build.log" >&2
        exit 1
    }
    cp "$src/COPYING.LGPLv2.1" "$prefix/"
    mv -f "$candidate" "$stamp"
fi

python3 "$root/scripts/deps.py" "$target"
source "$root/scripts/remote.sh"
source "$root/scripts/llama.sh"
cmake -S "$root" -B "$out/core" -DCMAKE_BUILD_TYPE=RelWithDebInfo \
    -DKOTOLIA_FFMPEG_ROOT="$prefix" ${cmake_flags[@]+"${cmake_flags[@]}"}
cmake --build "$out/core" --parallel "$jobs"
if [[ "$target" == android-* ]]; then
    mkdir -p "$root/build/jniLibs/$abi"
    cp "$out/core/libkotolia_audio_jni.so" "$root/build/jniLibs/$abi/"
    "$tools/llvm-strip" --strip-unneeded "$root/build/jniLibs/$abi/libkotolia_audio_jni.so"
fi
