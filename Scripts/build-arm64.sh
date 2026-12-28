#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
derived=${DERIVED_DATA_PATH:-"$root/DerivedData"}
products="$derived/Build/Products/Release"
app="$products/OpenEmu.app"
scheme=${1:-OpenEmu}

# Keep the Xcode projects usable in the IDE after the first build. The patches of a module are a stack:
# a later one may change lines an earlier one added. So find how many are applied, by taking them off
# again one by one in a scratch copy of the index, and add the rest.
apply_patches() {
    local module=$1 count i index patches=() name
    shift
    for name in "$@"; do patches+=("$root/Scripts/$name.patch"); done
    index=$(mktemp -d)
    for ((count = $#; count > 0; count--)); do
        rm -f "$index/index"
        GIT_INDEX_FILE="$index/index" git -C "$module" read-tree HEAD
        GIT_INDEX_FILE="$index/index" git -C "$module" add -A
        for ((i = count - 1; i >= 0; i--)); do
            GIT_INDEX_FILE="$index/index" git -C "$module" apply --cached --reverse "${patches[i]}" 2> /dev/null || break
        done
        if ((i < 0)); then break; fi
    done
    rm -rf "$index"
    for name in "${patches[@]:count}"; do git -C "$module" apply "$name"; done
}
apply_patches OpenEmu-Shaders zipfoundation shader-metal-version
apply_patches OpenEmuKit core-architecture plugin-minimum-os load-error-reason metal-core-pacing gl-viewport \
    bundled-plugins-first keyboard-events phase0-signposts game-controller
apply_patches OpenEmu-SDK keyboard-events-sdk game-controller-sdk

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

# Redirect legacy post-build installs away from the developer's Library.
mkdir -p "$derived/Library/Frameworks"
DERIVED_DATA_PATH="$derived" Scripts/build-pcsx.sh --archive-only
chd=("OE_CHD_HEADERS=\"$derived/pcsx_rearmed/deps/libchdr/include\"" "OE_CHD_LINK=\"$derived/pcsx_rearmed/libpcsx.a\" -lz")
settings=(-configuration Release -arch arm64 ARCHS=arm64 ONLY_ACTIVE_ARCH=NO -derivedDataPath "$derived"
          MACOSX_DEPLOYMENT_TARGET=27.0 CODE_SIGN_IDENTITY=- USER_LIBRARY_DIR="$derived/Library")
# Start from an empty bundle: Xcode leaves behind files the project no longer copies in.
rm -rf "$app"
xcodebuild -workspace OpenEmu.xcworkspace -scheme "$scheme" "${settings[@]}" "${chd[@]}"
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
