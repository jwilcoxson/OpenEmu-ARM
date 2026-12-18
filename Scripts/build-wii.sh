#!/bin/bash
# Builds the Wii system plug-in (OpenEmu/SystemPlugins/Wii, from OpenEmu's Dolphin branch), which has no
# target in OpenEmu.xcodeproj. Needs OpenEmuSystem.framework, so run it after the main build. Like the
# other system plug-ins it finds that framework through the app's own search path.
set -euo pipefail
cd "$(dirname "$0")/.."
derived=${DERIVED_DATA_PATH:-"$PWD/DerivedData"}
products="$derived/Build/Products/Release"
src=OpenEmu/SystemPlugins/Wii
plugin="$products/Wii.oesystemplugin"
contents="$plugin/Contents"

rm -rf "$plugin"
mkdir -p "$contents/MacOS" "$contents/Resources"
sed -e 's/\${EXECUTABLE_NAME}/Wii/; s/\${PRODUCT_NAME}/Wii/; s/\$(PRODUCT_BUNDLE_IDENTIFIER)/org.openemu.Wii/' \
    "$src/WII-info.plist" > "$contents/Info.plist"
plutil -insert LSMinimumSystemVersion -string 12.0 "$contents/Info.plist"
plutil -lint "$contents/Info.plist" >/dev/null
cp "$src/Controller-Mappings.plist" "$src/Controller-Preferences.plist" "$src/Keyboard-Mappings.plist" \
    "$contents/Resources/"
xcrun actool "$src/Images.xcassets" --compile "$contents/Resources" --platform macosx \
    --minimum-deployment-target 12.0 --output-format human-readable-text \
    --output-partial-info-plist "$derived/Wii-assets.plist" >/dev/null
xcrun clang -arch arm64 -mmacosx-version-min=12.0 -fobjc-arc -bundle \
    -F "$products" -framework OpenEmuSystem -framework Cocoa -I "$src" \
    "$src/OEWiiSystemController.m" "$src/OEWiiSystemResponder.m" -o "$contents/MacOS/Wii"
codesign -f -s - "$plugin"
echo "Built $plugin"
