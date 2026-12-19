#!/bin/bash
# Builds the Xbox system plug-in (OpenEmu/SystemPlugins/Xbox), which has no target in
# OpenEmu.xcodeproj. Needs OpenEmuSystem.framework and the CHD reader from build-pcsx.sh, so run it
# after the main build. The artwork and Controller-Preferences.plist come from draw-controller.swift.
set -euo pipefail
cd "$(dirname "$0")/.."
derived=${DERIVED_DATA_PATH:-"$PWD/DerivedData"}
products="$derived/Build/Products/Release"
src=OpenEmu/SystemPlugins/Xbox
plugin="$products/Xbox.oesystemplugin"
contents="$plugin/Contents"

rm -rf "$plugin"
mkdir -p "$contents/MacOS" "$contents/Resources"
cp "$src/Xbox-Info.plist" "$contents/Info.plist"
plutil -replace CFBundleExecutable -string Xbox "$contents/Info.plist"
plutil -replace CFBundleName -string Xbox "$contents/Info.plist"
plutil -replace CFBundleIdentifier -string org.openemu.Xbox "$contents/Info.plist"
plutil -replace CFBundlePackageType -string BNDL "$contents/Info.plist"
plutil -replace CFBundleDevelopmentRegion -string en "$contents/Info.plist"
plutil -insert LSMinimumSystemVersion -string 12.0 "$contents/Info.plist"
plutil -lint "$contents/Info.plist" > /dev/null
cp "$src/Controller-Mappings.plist" "$src/Controller-Preferences.plist" "$src/Keyboard-Mappings.plist" \
    "$contents/Resources/"
xcrun actool "$src/Images.xcassets" --compile "$contents/Resources" --platform macosx \
    --minimum-deployment-target 12.0 --output-format human-readable-text \
    --output-partial-info-plist "$derived/Xbox-assets.plist" > /dev/null
xcrun clang -arch arm64 -mmacosx-version-min=12.0 -fobjc-arc -fmodules -bundle \
    -F "$products" -framework OpenEmuSystem -framework Cocoa -I "$src" \
    -I "$derived/pcsx_rearmed/deps/libchdr/include" \
    "$src/OEXboxSystemController.m" "$src/OEXboxSystemResponder.m" \
    "$derived/pcsx_rearmed/libpcsx.a" -lz -o "$contents/MacOS/Xbox"
codesign -f -s - "$plugin"
echo "Built $plugin"
