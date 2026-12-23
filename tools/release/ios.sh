#!/usr/bin/env bash
# Package a Release device build without provisioning or developer credentials.
set -euo pipefail
tag=${1:?Expected version tag}
out=${2:?Expected output directory}
version=$(python3 tools/release/version.py "$tag")
app=native/build/xcode/Build/Products/Release-iphoneos/Kotolia.app
value() { /usr/libexec/PlistBuddy -c "Print :$1" "$app/Info.plist"; }
read -r display build <<< "$version"
[[ "$(value CFBundleShortVersionString)" == "${display%%-*}" ]]
[[ "$(value CFBundleVersion)" == "$build" && "$(cat "$app/VERSION.txt")" == "$display" ]]
[[ "$(value CFBundleIdentifier)" == com.siulyn.kotolia && "$(value DTPlatformName)" == iphoneos ]]
[[ "$(value CFBundleExecutable)" == Kotolia && "$(lipo -archs "$app/Kotolia")" == arm64 ]]
[[ -s "$app/KotoliaRemoteNotices.txt" ]]
if codesign -d "$app" 2>/dev/null; then
    echo "Expected an unsigned application" >&2
    exit 1
fi
if [[ -n "$(find "$app" \( -type l -o -name '*.mobileprovision' -o -name '*.p12' -o -name '*.key' \) -print)" ]]; then
    echo "Unexpected file in the application bundle" >&2
    exit 1
fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$out" "$tmp/Payload"
bundle="$tmp/Payload/Kotolia.app"
ditto --norsrc --noextattr "$app" "$bundle"
# Strip the vendor framework signature only from the staged copy.
framework="$bundle/Frameworks/SherpaOnnxC.framework"
[[ "$(lipo -archs "$framework/SherpaOnnxC")" == arm64 ]]
if codesign -d "$framework" 2>/dev/null; then
    codesign --remove-signature "$framework"
    rm -rf "$framework/_CodeSignature"
fi
if codesign -d "$framework/SherpaOnnxC" 2>/dev/null; then
    echo "Unexpected framework signature" >&2
    exit 1
fi
[[ -z "$(find "$bundle" -name _CodeSignature -print)" ]]
ipa="Kotolia-$tag-unsigned.ipa"
(cd "$tmp" && zip -q -X -r "$ipa" Payload -x '*/.DS_Store')
unzip -tq "$tmp/$ipa"
mv "$tmp/$ipa" "$out/$ipa"
