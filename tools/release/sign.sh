#!/usr/bin/env bash
# Run from the repository root with the keystore outside the release directory.
set -euo pipefail
tag=${1:?Expected a version tag}
unsigned=${2:?Expected an unsigned APK}
out=${3:?Expected a new output directory}
metadata=$(python3 tools/release/version.py "$tag")
read -r version build <<< "$metadata"
tools="${ANDROID_HOME:?}/build-tools/36.0.0"
mkdir "$out"
apk="$out/Kotolia-$tag-arm64-v8a.apk"
"$tools/zipalign" -c -P 16 4 "$unsigned"
"$tools/apksigner" sign --ks "${ANDROID_KEYSTORE_PATH:?}" --ks-key-alias kotolia \
    --ks-pass env:ANDROID_KEYSTORE_PASSWORD --v4-signing-enabled false --out "$apk" "$unsigned"
"$tools/apksigner" verify --verbose --print-certs "$apk" > "$out/verification.txt"
digest=$(awk '/^Signer #1 certificate SHA-256 digest:/ {print $NF}' "$out/verification.txt")
test "$digest" = "$(cat android/release-cert.sha256)" || { echo 'Unexpected signing certificate' >&2; exit 1; }
"$tools/aapt" dump badging "$apk" > "$out/badging.txt"
grep -F "package: name='com.siulyn.kotolia' versionCode='$build' versionName='$version'" "$out/badging.txt"
grep -Fx "native-code: 'arm64-v8a'" "$out/badging.txt"
if grep -q '^application-debuggable' "$out/badging.txt"; then exit 1; fi
for lib in kotolia_audio_jni kotolia_remote onnxruntime sherpa-onnx-c-api llama ggml-cpu; do
    unzip -tq "$apk" "lib/arm64-v8a/lib$lib.so"
done
echo "Verified release signing certificate: $digest"
