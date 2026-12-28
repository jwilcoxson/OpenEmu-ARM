#!/bin/bash
# Builds the xemu Xbox core as an OpenEmu plug-in: xemu-libretro (xemu with a libretro frontend),
# rendering with OpenGL through the shared host in Libretro/, plus the adapter in Libretro/Xemu.
# Its libraries (glib, pixman, epoxy, slirp...) come from MacPorts' signed binary packages, fetched
# by xemu's own scripts/download-macos-libs.py, and ship in the plug-in's Frameworks folder.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
derived=${DERIVED_DATA_PATH:-"$root/DerivedData"}
src="$derived/libretro/Xemu"
products="$derived/Build/Products/Release"
bundle="$products/Xemu.oecoreplugin"
contents="$bundle/Contents"
revision=e1cd18126289e44dc2a6a3fdb0562e7f58764872
min=14.0   # the MacPorts libraries are built for macOS 14

# ninja, pkg-config and the Python modules xemu's configure and download script use: from a
# private virtualenv (Xcode ships none of them).
venv="$derived/tools-venv"
[[ -x "$venv/bin/ninja" ]] || { python3 -m venv "$venv" && "$venv/bin/pip" install -q cmake ninja; }
"$venv/bin/python3" -c 'import yaml, requests, tomli' 2>/dev/null || "$venv/bin/pip" install -q pyyaml requests tomli
[[ -x "$venv/bin/pkgconf" ]] || "$venv/bin/pip" install -q pkgconf
export PATH="$venv/bin:$PATH"

if [[ ! -d "$src/.git" ]]; then
    git init -q "$src"
    git -C "$src" remote add origin https://github.com/WizzardSK/xemu-libretro.git
fi
if [[ $(git -C "$src" rev-parse HEAD 2>/dev/null || true) != "$revision" ]]; then
    git -C "$src" fetch -q --depth=1 origin "$revision"
    git -C "$src" checkout -q --force --detach "$revision"
fi
patch="$root/Scripts/xemu.patch"
if [[ -f $patch ]] && ! git -C "$src" apply --reverse --check --quiet "$patch" 2>/dev/null; then
    git -C "$src" checkout -q --force HEAD -- .   # drop an older version of the patch
    git -C "$src" clean -fdq -- target            # and the files it added
    git -C "$src" apply "$patch"
fi

lib="$src/macos-libs/arm64/opt/local"
if [[ ! -f "$src/macos-libs/complete" ]]; then   # an interrupted download resumes
    (cd "$src" && python3 scripts/download-macos-libs.py arm64)
    touch "$src/macos-libs/complete"
fi

# The libretro frontend includes the Vulkan headers even when, as here, it renders with OpenGL.
vulkan="$derived/libretro/Vulkan-Headers"
if [[ ! -f "$vulkan/include/vulkan/vulkan.h" ]]; then
    git init -q "$vulkan"
    git -C "$vulkan" remote add origin https://github.com/KhronosGroup/Vulkan-Headers.git 2> /dev/null || true
    git -C "$vulkan" fetch -q --depth=1 origin 1d9bcc9af77d93ba355b15994b9f82a130e9df3a   # v1.3.296
    git -C "$vulkan" checkout -q --force --detach FETCH_HEAD
fi

# The frontend also links xemu's Vulkan renderer, which meson builds only when `brew --prefix
# vulkan-headers` names the headers. Answer that from the pinned copy, not from Homebrew.
shims="$derived/libretro/xemu-shims"
mkdir -p "$shims"
printf '#!/bin/sh\n[ "$1 $2" = "--prefix vulkan-headers" ] && echo "%s" && exit 0\nexit 1\n' "$vulkan" > "$shims/brew"
chmod +x "$shims/brew"
export PATH="$shims:$PATH"   # also for ninja, which reruns meson when a build file changes

if [[ ! -f "$src/build/build.ninja" ]]; then
    sdk=$(xcrun --sdk macosx --show-sdk-path)
    flags="-arch arm64 -target arm64-apple-macos$min -isysroot $sdk -I$lib/include -I$vulkan/include -mmacosx-version-min=$min"
    (cd "$src" && PKG_CONFIG="$venv/bin/pkgconf" PKG_CONFIG_LIBDIR="$lib/lib/pkgconfig" \
        CFLAGS="$flags" LDFLAGS="-arch arm64 -isysroot $sdk" ./configure \
        --extra-cflags="-DXBOX=1 -Wno-error $flags" --extra-ldflags="-headerpad_max_install_names" \
        --target-list=i386-softmmu --disable-cocoa --cross-prefix= -Dlibretro=true -Db_staticpic=true)
fi
ninja -C "$src/build" xemu_libretro.dylib
core="$src/build/xemu_libretro.dylib"

rm -rf "$bundle"
mkdir -p "$contents/MacOS" "$contents/Frameworks" "$contents/Resources"
cp Libretro/Xemu/Info.plist "$contents/"
cp "$src/LICENSE" "$src/COPYING" "$src/COPYING.LIB" "$contents/Resources/"
cp "$core" "$contents/Frameworks/"
strip -x "$contents/Frameworks/xemu_libretro.dylib"
install_name_tool -id @rpath/xemu_libretro.dylib "$contents/Frameworks/xemu_libretro.dylib"

# The MacPorts libraries the core links (install names under /opt/local/lib), found through @rpath.
copy_deps() {
    local binary=$1 dep name
    for dep in $(otool -L "$binary" | awk 'NR > 1 { print $1 }' | grep '^/opt/local/'); do
        name=$(basename "$dep")
        install_name_tool -change "$dep" "@rpath/$name" "$binary"
        [[ -f "$contents/Frameworks/$name" ]] && continue
        cp -L "$lib/lib/$name" "$contents/Frameworks/$name"
        chmod u+w "$contents/Frameworks/$name"
        install_name_tool -id "@rpath/$name" "$contents/Frameworks/$name"
        install_name_tool -add_rpath @loader_path "$contents/Frameworks/$name" 2> /dev/null || true
        copy_deps "$contents/Frameworks/$name"
    done
}
install_name_tool -add_rpath @loader_path "$contents/Frameworks/xemu_libretro.dylib" 2> /dev/null || true
copy_deps "$contents/Frameworks/xemu_libretro.dylib"
foreign=$(for f in "$contents"/Frameworks/*.dylib; do otool -L "$f" | awk 'NR > 1 { print $1 }'; done |
    grep -vE '^(/usr/lib/|/System/|@rpath/)' | sort -u || true)
if [[ -n $foreign ]]; then
    echo "xemu links libraries that aren't bundled:" >&2; echo "$foreign" >&2; exit 1
fi

xcrun clang -arch arm64 -mmacosx-version-min=$min -fobjc-arc -bundle -DOELibretroCore=OELibretroCore_Xemu \
    -F "$products" -framework OpenEmuBase -framework Cocoa -framework OpenGL \
    -I Libretro -I OpenEmu/SystemPlugins/Xbox Libretro/LibretroCore.m Libretro/Xemu/Core.m \
    "$contents/Frameworks/xemu_libretro.dylib" -Wl,-rpath,@loader_path/../Frameworks -o "$contents/MacOS/Xemu"
codesign -f -s - "$contents"/Frameworks/*.dylib
codesign -f -s - "$bundle"
echo "Built $bundle"
