#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"
developer_dir="${DEVELOPER_DIR:-$(/usr/bin/xcode-select -p)}"
toolchain="$developer_dir/Toolchains/XcodeDefault.xctoolchain/usr/bin"
sdk="$developer_dir/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
sdk_version="$(/usr/bin/plutil -extract Version raw "$sdk/SDKSettings.plist")"
minimum_macos="14.0"
output="${1:-$PWD/build}"
mkdir -p "$output"
output="$(cd "$output" && pwd)"
app_name="$(/usr/bin/plutil -extract CFBundleDisplayName raw Info.plist)"
bundle="$output/$app_name.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" "$output/module-cache"
cp Info.plist "$bundle/Contents/Info.plist"
cp Resources/AppIcon.icns "$bundle/Contents/Resources/AppIcon.icns"
for localization in Resources/*.lproj; do
    /usr/bin/ditto "$localization" "$bundle/Contents/Resources/$(basename "$localization")"
done
for arch in arm64 x86_64; do
    # Keep the linked SDK version distinct from the oldest supported macOS.
    "$toolchain/swiftc" -sdk "$sdk" -tools-directory "$toolchain" \
        -target "$arch-apple-macos$minimum_macos" -module-cache-path "$output/module-cache" \
        -Xlinker -platform_version -Xlinker macos -Xlinker "$minimum_macos" -Xlinker "$sdk_version" \
        -O Sources/*.swift -o "$output/GoldenGateClock-$arch"
done
"$toolchain/lipo" -create "$output/GoldenGateClock-arm64" "$output/GoldenGateClock-x86_64" \
    -output "$bundle/Contents/MacOS/GoldenGateClock"
/usr/bin/codesign --force --sign - "$bundle"
printf '%s\n' "$bundle"
