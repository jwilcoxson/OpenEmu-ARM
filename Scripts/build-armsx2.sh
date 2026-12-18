#!/bin/bash
# Builds the ARMSX2 PlayStation 2 core (PCSX2 with ARM64 recompilers) as an OpenEmu plug-in:
# ARMSX2's libretro core, patched to render with Metal into OpenEmu's texture, plus the adapter
# in ARMSX2/. The first run builds ARMSX2's dependencies, which takes a while.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
derived=${DERIVED_DATA_PATH:-"$root/DerivedData"}
src="$derived/armsx2"
deps="$derived/armsx2-deps"
build="$src/build"
products="$derived/Build/Products/Release"
bundle="$products/ARMSX2.oecoreplugin"
contents="$bundle/Contents"
revision=fcd30105de39d9e96a096ff14357d729b3036726

# cmake and ninja: from PATH, else a private virtualenv (Xcode ships neither).
if ! command -v cmake > /dev/null || ! command -v ninja > /dev/null; then
    [[ -x "$derived/tools-venv/bin/ninja" ]] || { python3 -m venv "$derived/tools-venv" && "$derived/tools-venv/bin/pip" install -q cmake ninja; }
    export PATH="$derived/tools-venv/bin:$PATH"
fi

if [[ ! -d "$src/.git" ]]; then
    git init "$src"
    git -C "$src" remote add origin https://github.com/ARMSX2/ARMSX2.git
fi
if [[ $(git -C "$src" rev-parse HEAD 2>/dev/null || true) != "$revision" ]]; then
    git -C "$src" fetch --depth=1 origin "$revision"
    git -C "$src" checkout --force --detach "$revision"
fi
patch="$root/Scripts/armsx2.patch"
if ! git -C "$src" apply --reverse --check --quiet "$patch" 2>/dev/null; then
    git -C "$src" apply "$patch"
fi

if [[ ! -f "$deps/lib/libSDL3.dylib" ]]; then
    mkdir -p "$derived/armsx2-deps-build"
    (cd "$derived/armsx2-deps-build" && OSX_ARCH=arm64 BUILD_QT=0 BUILD_FFMPEG=0 \
        bash -e "$src/.github/workflows/scripts/macos/build-dependencies-slice.sh" "$deps")
fi

cmake -G Ninja -S "$src" -B "$build" -DCMAKE_PREFIX_PATH="$deps" -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=12.0 -DDISABLE_ADVANCE_SIMD=ON \
    -DCMAKE_DISABLE_PRECOMPILE_HEADERS=ON -DENABLE_QT_UI=OFF -DENABLE_GSRUNNER=OFF -DENABLE_VURUNNER=OFF \
    -DENABLE_EERUNNER=OFF -DENABLE_SDL_FRONTEND=OFF -DENABLE_TESTS=OFF -DENABLE_LIBRETRO=ON \
    -DUSE_VULKAN=OFF -DUSE_OPENGL=OFF > /dev/null
ninja -C "$build" pcsx2-libretro
core=$(find "$build" -name 'armsx2_libretro.dylib' -type f | head -1)
[[ -n $core ]] || { echo "armsx2_libretro.dylib was not built" >&2; exit 1; }

rm -rf "$bundle"
mkdir -p "$contents/MacOS" "$contents/Frameworks" "$contents/Resources"
cp ARMSX2/Info.plist "$contents/"
cp "$src/COPYING.GPLv3" "$contents/Resources/"

# The core library and the dependency dylibs it links, all found through @rpath.
cp "$core" "$contents/Frameworks/"
install_name_tool -id @rpath/armsx2_libretro.dylib "$contents/Frameworks/armsx2_libretro.dylib"
copy_deps() {
    local binary=$1 dep name
    for dep in $(otool -L "$binary" | awk 'NR > 1 { print $1 }' | grep -E "^($deps|@rpath)/"); do
        name=$(basename "$dep")
        [[ -f "$contents/Frameworks/$name" ]] && continue
        cp -L "$deps/lib/$name" "$contents/Frameworks/$name"
        chmod u+w "$contents/Frameworks/$name"
        install_name_tool -id "@rpath/$name" "$contents/Frameworks/$name"
        copy_deps "$contents/Frameworks/$name"
    done
}
copy_deps "$contents/Frameworks/armsx2_libretro.dylib"
for lib in "$contents"/Frameworks/*.dylib; do
    for dep in $(otool -L "$lib" | awk 'NR > 1 { print $1 }' | grep "^$deps/"); do
        install_name_tool -change "$dep" "@rpath/$(basename "$dep")" "$lib"
    done
    install_name_tool -add_rpath @loader_path "$lib" 2> /dev/null || true
done

# PCSX2's runtime resources (GameIndex, fonts, shaders) and the GS Metal shader library.
ditto "$src/bin/resources" "$contents/Resources/resources"
air="$build/oe-metal"
mkdir -p "$air"
airs=()
for shader in "$src"/pcsx2/GS/Renderers/Metal/*.metal; do
    out="$air/$(basename "$shader" .metal).air"
    xcrun metal -ffast-math -std=macos-metal2.3 -target air64-apple-macos11.0 -c "$shader" -o "$out"
    airs+=("$out")
done
xcrun metallib -o "$contents/Resources/resources/Metal23.metallib" "${airs[@]}"

xcrun clang++ -arch arm64 -mmacosx-version-min=12.0 -std=c++17 -fobjc-arc -bundle \
    -F "$products" -framework OpenEmuBase -framework Cocoa -framework Metal \
    -I "$src/3rdparty/libretro" -I "OpenEmu/SystemPlugins/PlayStation 2" \
    ARMSX2/Core.mm "$contents/Frameworks/armsx2_libretro.dylib" \
    -Wl,-rpath,@loader_path/../Frameworks -o "$contents/MacOS/ARMSX2"
codesign -f -s - "$contents"/Frameworks/*.dylib
codesign -f -s - "$bundle"
