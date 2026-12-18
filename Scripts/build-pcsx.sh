#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
derived=${DERIVED_DATA_PATH:-"$PWD/DerivedData"}
src="$derived/pcsx_rearmed"
products="$derived/Build/Products/Release"
contents="$products/PCSXReARMed.oecoreplugin/Contents"
revision=e18c57469424764a191275868fa292da5899cb42
if [[ ! -d "$src/.git" ]]; then
    git init "$src"
    git -C "$src" remote add origin https://github.com/libretro/pcsx_rearmed.git
fi
if [[ $(git -C "$src" rev-parse HEAD 2>/dev/null || true) != "$revision" ]]; then
    git -C "$src" fetch --depth=1 origin "$revision"
    git -C "$src" checkout --detach "$revision"
fi
patch="$PWD/PCSXReARMed/cue-size.patch"
if ! git -C "$src" apply --reverse --check --quiet "$patch"; then
    git -C "$src" apply "$patch"
fi
make -C "$src" -f Makefile.libretro -j6 platform=osx ARCH=arm64 \
    ARCHFLAGS="-arch arm64 -mmacosx-version-min=12.0" STATIC_LINKING=1 TARGET=libpcsx.a
# System plug-ins also use the archive's libchdr objects for disc identification.
if [[ ${1:-} == --archive-only ]]; then exit 0; fi
mkdir -p "$contents/MacOS" "$contents/Resources"
cp PCSXReARMed/Info.plist "$contents/"
cp "$src/COPYING" "$src/AUTHORS" "$contents/Resources/"
xcrun clang -arch arm64 -mmacosx-version-min=12.0 -fobjc-arc -bundle \
    -F "$products" -framework OpenEmuBase -framework Cocoa \
    -I "$src/deps/libretro-common/include" -I OpenEmu/SystemPlugins/PlayStation \
    PCSXReARMed/Core.m "$src/libpcsx.a" -o "$contents/MacOS/PCSXReARMed"
codesign -f -s - "$products/PCSXReARMed.oecoreplugin"
