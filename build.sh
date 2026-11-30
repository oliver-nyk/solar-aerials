#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"
developer_dir="${DEVELOPER_DIR:-$(/usr/bin/xcode-select -p)}"
toolchain="$developer_dir/Toolchains/XcodeDefault.xctoolchain/usr/bin"
sdk="$developer_dir/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
output="${1:-$PWD/build}"
mkdir -p "$output"
output="$(cd "$output" && pwd)"
bundle="$output/Solar Aerials.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" "$output/module-cache"
cp Info.plist "$bundle/Contents/Info.plist"
cp Resources/AppIcon.icns "$bundle/Contents/Resources/AppIcon.icns"
for localization in Resources/*.lproj; do
    /usr/bin/ditto "$localization" "$bundle/Contents/Resources/$(basename "$localization")"
done
for arch in arm64 x86_64; do
    "$toolchain/swiftc" -sdk "$sdk" -tools-directory "$toolchain" \
        -target "$arch-apple-macos14.0" -module-cache-path "$output/module-cache" \
        -O Sources/*.swift -o "$output/GoldenGateClock-$arch"
done
"$toolchain/lipo" -create "$output/GoldenGateClock-arm64" "$output/GoldenGateClock-x86_64" \
    -output "$bundle/Contents/MacOS/GoldenGateClock"
/usr/bin/codesign --force --sign - "$bundle"
printf '%s\n' "$bundle"
