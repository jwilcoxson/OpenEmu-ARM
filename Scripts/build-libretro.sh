#!/bin/bash
# Builds the cores OpenEmu runs through Libretro/LibretroCore: Mesen (NES), melonDS DS (DS),
# Mupen64Plus-Next (N64), Flycast (Dreamcast), Dolphin (GameCube, Wii), PicoDrive (32X), Beetle Saturn
# and Beetle VB (Virtual Boy). Each pinned source is
# fetched into DerivedData, built as a libretro library for arm64, and wrapped in a .oecoreplugin
# with the shared host and the core's adapter in Libretro/<Core>.
#   Scripts/build-libretro.sh [Core...]     builds every core when none is named
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
derived=${DERIVED_DATA_PATH:-"$root/DerivedData"}
products="$derived/Build/Products/Release"
jobs=$(sysctl -n hw.ncpu)
export MACOSX_DEPLOYMENT_TARGET=12.0

# cmake and ninja: from PATH, else a private virtualenv (Xcode ships neither).
if ! command -v cmake > /dev/null || ! command -v ninja > /dev/null; then
    [[ -x "$derived/tools-venv/bin/ninja" ]] || { python3 -m venv "$derived/tools-venv" && "$derived/tools-venv/bin/pip" install -q cmake ninja; }
    export PATH="$derived/tools-venv/bin:$PATH"
fi

# Core | GitHub repository | revision | systems (OpenEmu/SystemPlugins folders the adapter includes)
cores=(
    "PPSSPP|hrydgard/ppsspp|cff8ff8fc30f6402ce731dc8cd92848865925974|PSP"
    "Mesen|libretro/Mesen|db07fcfce64cb09e95b4c61bff39d94c457eeddb|NES"
    "melonDS|JesseTG/melonds-ds|f394adbacb5722ee97c1b37c8064da9a25818310|NDS"
    "Mupen64PlusNext|libretro/mupen64plus-libretro-nx|8623e490a8773fcb6c10f424cebbdb0ac44e88ea|N64"
    "Flycast|flyinghead/flycast|fbe185a064750d94dea8d6a81657a1a89b49d1a9|Dreamcast"
    "Dolphin|libretro/dolphin|255dd775a7b32dd3f92fb6f82a82d2bcf93f8bc0|GameCube Wii"
    "PicoDrive|libretro/picodrive|dbdec263599e9aed2a845899ee7e2c32ee74ef0c|Sega 32X"
    "BeetleSaturn|libretro/beetle-saturn-libretro|0094b49fc0c01acb6d6636506559ed6c7378ae1f|Saturn"
    "BeetleVB|libretro/beetle-vb-libretro|3d8052cfee21bf3987545edc684c37f150155d4f|Virtual Boy"
)

fetch() {
    local src=$1 repo=$2 revision=$3
    if [[ ! -d "$src/.git" ]]; then
        git init -q "$src"
        git -C "$src" remote add origin "https://github.com/$repo.git"
    fi
    if [[ $(git -C "$src" rev-parse HEAD 2>/dev/null || true) != "$revision" ]]; then
        git -C "$src" fetch -q --depth=1 origin "$revision"
        git -C "$src" checkout -q --force --detach "$revision"
    fi
    # Fixes for the current toolchain, kept as Scripts/<core>.patch (lower-case core name).
    local patch="$root/Scripts/$(echo "${src##*/}" | tr '[:upper:]' '[:lower:]').patch"
    if [[ -f $patch ]] && ! git -C "$src" apply --reverse --check --quiet "$patch" 2>/dev/null; then
        git -C "$src" apply "$patch"
    fi
    if [[ $repo == hrydgard/ppsspp ]]; then
        # Omit unrelated frontends and upstream test collections.
        git -C "$src" submodule update -q --init --recursive --depth 1 --jobs 8 ext/armips ext/glslang ext/SPIRV-Cross ext/rapidjson ext/miniupnp ext/zstd ext/cpu_features ext/rcheevos ext/libchdr ext/lua ext/freetype ext/nanosvg ext/aemu_postoffice libretro/libretro-common ext/OpenXR-SDK
    elif [[ -f "$src/.gitmodules" ]]; then
        git -C "$src" -c url."https://github.com/".insteadOf="git@github.com:" \
            submodule update -q --init --recursive --depth 1 --jobs 8
    fi
}

cmake_build() {
    local src=$1 target=$2; shift 2
    cmake -G Ninja -S "$src" -B "$src/build" -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_ARCHITECTURES=arm64 \
        -DCMAKE_OSX_DEPLOYMENT_TARGET=12.0 "$@" > /dev/null
    ninja -C "$src/build" "$target"
}

# Each sets lib to the built libretro library.
build_PPSSPP() {
    cmake_build "$1" ppsspp_libretro -DLIBRETRO=ON -DHEADLESS=OFF -DUSE_DISCORD=OFF -DUSE_SYSTEM_LIBPNG=OFF -DUSE_SYSTEM_ZSTD=OFF -DUSE_SYSTEM_FREETYPE=OFF -DUSE_SYSTEM_LIBCHDR=OFF -DUSE_SYSTEM_MINIUPNPC=OFF -DCMAKE_POLICY_VERSION_MINIMUM=3.5
    lib="$1/build/lib/ppsspp_libretro.dylib"
}
build_Mesen() {
    make -C "$1/Libretro" -j"$jobs" platform=osx arch=arm
    lib="$1/Libretro/mesen_libretro.dylib"
}
build_melonDS() {
    # A linkable dylib rather than a loadable module.
    cmake_build "$1" melondsds_libretro -DENABLE_OPENGL=OFF -DENABLE_JIT=ON -DBUILD_TESTING=OFF \
        -DBUILD_AS_SHARED_LIBRARY=ON
    lib=$(find "$1/build" -name melondsds_libretro.dylib -type f | head -1)
}
build_Mupen64PlusNext() {
    # Upstream's macOS target runs the cached interpreter. The Vulkan renderers (ParaLLEl) are left
    # out: OpenEmu offers OpenGL, which GLideN64 uses.
    make -C "$1" -j"$jobs" platform=osx HAVE_PARALLEL_RDP=0 HAVE_PARALLEL_RSP=0 LLE=0
    lib="$1/mupen64plus_next_libretro.dylib"
}
build_Flycast() {
    cmake_build "$1" flycast_libretro -DLIBRETRO=ON -DUSE_VULKAN=OFF -DUSE_OPENMP=OFF
    lib=$(find "$1/build" -name flycast_libretro.dylib -type f | head -1)
}
build_Dolphin() {
    cmake_build "$1" dolphin_libretro -DLIBRETRO=ON -DENABLE_QT=OFF -DENABLE_NOGUI=OFF -DENABLE_TESTS=OFF \
        -DENABLE_VULKAN=OFF -DENABLE_ANALYTICS=OFF -DENABLE_AUTOUPDATE=OFF -DUSE_DISCORD_PRESENCE=OFF \
        -DUSE_RETRO_ACHIEVEMENTS=OFF -DENABLE_SDL=OFF -DENABLE_CUBEB=OFF -DSKIP_POSTPROCESS_BUNDLE=ON \
        -DHAVE_PIPE2=OFF   # the SDK has pipe2 only from macOS 27; curl would use it anyway
    lib=$(find "$1/build" -name dolphin_libretro.dylib -type f | head -1)
}
build_PicoDrive() {
    make -C "$1" -f Makefile.libretro -j"$jobs" platform=osx ARCH=arm64
    lib="$1/picodrive_libretro.dylib"
}
build_BeetleSaturn() {
    # Its DSP recompilers support only x86 and Linux.
    make -C "$1" -j"$jobs" platform=osx arch=arm WANT_JIT=0
    lib="$1/mednafen_saturn_libretro.dylib"
}
build_BeetleVB() {
    make -C "$1" -j"$jobs" platform=osx arch=arm
    lib="$1/mednafen_vb_libretro.dylib"
}

bundle() {
    local name=$1 systems=$2 src=$3
    local plugin="$products/$name.oecoreplugin"
    local contents="$plugin/Contents" libname
    libname=$(basename "$lib")
    rm -rf "$plugin"
    mkdir -p "$contents/MacOS" "$contents/Frameworks" "$contents/Resources"
    cp "Libretro/$name/Info.plist" "$contents/"
    cp "$lib" "$contents/Frameworks/$libname"
    install_name_tool -id "@rpath/$libname" "$contents/Frameworks/$libname"
    # Only the system may be linked: anything else (Homebrew, a stray build) wouldn't ship.
    local foreign
    foreign=$(otool -L "$contents/Frameworks/$libname" | awk 'NR > 2 { print $1 }' | grep -vE '^(/usr/lib/|/System/)' || true)
    if [[ -n $foreign ]]; then
        echo "$name links libraries that don't ship with macOS:" >&2; echo "$foreign" >&2; exit 1
    fi
    find "$src" -maxdepth 1 -type f \( -iname 'license*' -o -iname 'copying*' \) -exec cp {} "$contents/Resources/" \;
    # Folder names can contain spaces, so each name in the list that is not a folder joins the next one.
    local includes=() system="" word
    for word in $systems; do
        system="${system:+$system }$word"
        if [[ -d "OpenEmu/SystemPlugins/$system" ]]; then
            includes+=(-I "OpenEmu/SystemPlugins/$system")
            system=""
        fi
    done
    [[ -z $system ]] || { echo "$name: no system plug-in folder $system" >&2; exit 1; }
    xcrun clang -arch arm64 -mmacosx-version-min=12.0 -fobjc-arc -bundle -DOELibretroCore="OELibretroCore_$name" \
        -F "$products" -framework OpenEmuBase -framework Cocoa -framework OpenGL \
        -I Libretro "${includes[@]}" Libretro/LibretroCore.m "Libretro/$name/Core.m" \
        "$contents/Frameworks/$libname" -Wl,-rpath,@loader_path/../Frameworks -o "$contents/MacOS/$name"
    if [[ $name == PPSSPP ]]; then
        ditto "$src/build/assets" "$contents/Resources/PPSSPP"
        test -f "$contents/Resources/PPSSPP/compat.ini"
    fi
    if [[ $name == Dolphin ]]; then ditto "$src/Data/Sys" "$contents/Resources/Sys"; fi
    codesign -f -s - "$contents/Frameworks/$libname"
    codesign -f -s - "$plugin"
    echo "Built $plugin"
}

wanted=("$@")
for entry in "${cores[@]}"; do
    IFS='|' read -r name repo revision systems <<< "$entry"
    if (( ${#wanted[@]} )) && [[ ! " ${wanted[*]} " == *" $name "* ]]; then continue; fi
    src="$derived/libretro/$name"
    fetch "$src" "$repo" "$revision"
    "build_$name" "$src"
    [[ -f $lib ]] || { echo "$name: no libretro library was built" >&2; exit 1; }
    bundle "$name" "$systems" "$src"
done
