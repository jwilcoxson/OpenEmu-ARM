#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
derived=${DERIVED_DATA_PATH:-"$root/DerivedData"}
products="$derived/Build/Products/Release"
app="$products/OpenEmu.app"
scheme=${1:-OpenEmu}

# Keep the Xcode projects usable in the IDE after the first build.
apply_patch_once() {
    local module=$1 patch="$root/Scripts/$2.patch"
    if ! git -C "$module" apply --reverse --check --quiet "$patch"; then
        git -C "$module" apply "$patch"
    fi
}
apply_patch_once OpenEmu-Shaders zipfoundation
apply_patch_once OpenEmuKit core-architecture
apply_patch_once OpenEmuKit plugin-minimum-os
apply_patch_once OpenEmuKit load-error-reason
apply_patch_once OpenEmuKit metal-core-pacing
apply_patch_once OpenEmuKit gl-viewport
apply_patch_once OpenEmuKit bundled-plugins-first
apply_patch_once OpenEmuKit keyboard-events
apply_patch_once OpenEmu-SDK keyboard-events-sdk

# The app ships one core per system. Xcode cores: plug-in name, project, scheme.
core_list=(
    "Stella|Stella/Stella.xcodeproj|Stella"
    "SNES9x|SNES9x/SNES9x.xcodeproj|SNES9x"
    "Gambatte|Gambatte/Gambatte.xcodeproj|Gambatte"
    "GenesisPlus|GenesisPlus/GenesisPlus.xcodeproj|GenesisPlus"
    "mGBA|mGBA/mGBA.xcodeproj|mGBA"
)
# Cores built from upstream sources by their own scripts.
script_cores=(PPSSPP PCSXReARMed ARMSX2 Mesen Mupen64PlusNext Dolphin Flycast melonDS Xemu
              PicoDrive BeetleSaturn BeetleVB)

# The systems those cores run. Everything else the scheme builds is left out of the app.
systems=("Atari 2600" "NES" "SuperNES" "GameBoy" "GameBoy Advance" "Genesis" "Sega CD" "SegaMasterSystem"
         "GameGear" "SG-1000" "PSP" "PlayStation" "PlayStation 2" "N64" "GameCube" "Wii" "Dreamcast" "NDS"
         "Xbox" "Sega 32X" "Saturn" "Virtual Boy")
# Systems the standard scheme leaves out (they ship only with the Experimental schemes).
extra_systems=("Dreamcast" "PlayStation 2")

# Redirect legacy post-build installs away from the developer's Library.
mkdir -p "$derived/Library/Frameworks"
DERIVED_DATA_PATH="$derived" Scripts/build-pcsx.sh --archive-only
chd=("OE_CHD_HEADERS=\"$derived/pcsx_rearmed/deps/libchdr/include\"" "OE_CHD_LINK=\"$derived/pcsx_rearmed/libpcsx.a\" -lz")
settings=(-configuration Release -arch arm64 ARCHS=arm64 ONLY_ACTIVE_ARCH=NO -derivedDataPath "$derived"
          MACOSX_DEPLOYMENT_TARGET=27.0 CODE_SIGN_IDENTITY=- USER_LIBRARY_DIR="$derived/Library")
xcodebuild -workspace OpenEmu.xcworkspace -scheme "$scheme" "${settings[@]}" "${chd[@]}"
system_targets=()
for system in "${extra_systems[@]}"; do system_targets+=(-target "$system"); done
xcodebuild -project OpenEmu/OpenEmu.xcodeproj "${system_targets[@]}" "${chd[@]}" -configuration Release ARCHS=arm64 \
    ONLY_ACTIVE_ARCH=NO MACOSX_DEPLOYMENT_TARGET=27.0 CODE_SIGN_IDENTITY=- \
    SYMROOT="$derived/Build/Products" OBJROOT="$derived/Build/Intermediates.noindex"
# SKIP_CORES=1 reuses cores already built into DerivedData (e.g. for a second scheme).
if [[ ${SKIP_CORES:-0} != 1 ]]; then
for entry in "${core_list[@]}"; do
    IFS='|' read -r core project core_scheme <<< "$entry"
    xcodebuild -project "$project" -scheme "$core_scheme" "${settings[@]}"
done
DERIVED_DATA_PATH="$derived" Scripts/build-pcsx.sh
DERIVED_DATA_PATH="$derived" Scripts/build-armsx2.sh
DERIVED_DATA_PATH="$derived" Scripts/build-libretro.sh
DERIVED_DATA_PATH="$derived" Scripts/build-xemu.sh
fi
DERIVED_DATA_PATH="$derived" Scripts/build-wii.sh
DERIVED_DATA_PATH="$derived" Scripts/build-xbox.sh

# Replace whatever the scheme copied in with exactly the lineup above.
plugins="$app/Contents/PlugIns"
rm -rf "$plugins/Systems" "$plugins/Cores"
mkdir -p "$plugins/Systems" "$plugins/Cores"
for system in "${systems[@]}"; do
    ditto "$products/$system.oesystemplugin" "$plugins/Systems/$system.oesystemplugin"
done
for entry in "${core_list[@]}" "${script_cores[@]}"; do
    core=${entry%%|*}
    ditto "$products/$core.oecoreplugin" "$plugins/Cores/$core.oecoreplugin"
    # Bundled cores change only with the app. Upstream's feeds would download other builds of them.
    plutil -remove SUFeedURL "$plugins/Cores/$core.oecoreplugin/Contents/Info.plist" 2> /dev/null || true
done
# Strip every non-arm64 slice, including prebuilt package binaries, so the app is pure arm64.
while IFS= read -r -d '' binary; do
    [[ $(file -b "$binary") == Mach-O* ]] || continue
    if [[ $(lipo -archs "$binary") != arm64 ]]; then
        lipo -thin arm64 "$binary" -output "$binary.thin" && mv "$binary.thin" "$binary"
    fi
done < <(find "$app" -type f -print0)
codesign --force --deep --sign - --preserve-metadata=entitlements,flags "$app"
codesign --verify --deep --strict "$app"

while IFS= read -r -d '' binary; do
    if [[ $(file -b "$binary") == Mach-O* && $(lipo -archs "$binary") != arm64 ]]; then
        echo "Not pure arm64: $binary ($(lipo -archs "$binary"))" >&2; exit 1
    fi
done < <(find "$app" -type f -print0)
file "$app/Contents/MacOS/OpenEmu"
