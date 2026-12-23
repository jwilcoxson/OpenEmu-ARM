#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
products="${DERIVED_DATA_PATH:-$PWD/DerivedData}/Build/Products/Release"
app=${TEST_APP_PATH:-"$products/OpenEmu.app"}
native="$app/Contents/PlugIns/Cores/SNES9x.oecoreplugin"
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
xcrun clang -fobjc-arc -framework Foundation Libretro/SystemDirectoryTest.m -o "$temp/directories"
"$temp/directories" "$temp"
xcrun clang -fobjc-arc -DOELibretroCore=OELibretroCore_RumbleTest -I Libretro -F "$products" -framework OpenEmuBase \
    -framework Cocoa -framework OpenGL -Wl,-rpath,"$app/Contents/Frameworks" \
    Libretro/LibretroCore.m Libretro/RumbleTest.m -o "$temp/rumble"
mkdir -p "$temp/rumble-support"
"$temp/rumble" "$temp/rumble-support"
intel="$temp/SNES9x.oecoreplugin"
mkdir -p "$intel/Contents/MacOS"
cp "$native/Contents/Info.plist" "$intel/Contents/"
# Minimal x86_64 MH_BUNDLE header: enough for Bundle.executableArchitectures, no Intel toolchain needed.
printf '\xcf\xfa\xed\xfe\x07\x00\x00\x01\x03\x00\x00\x00\x08\x00\x00\x00' > "$intel/Contents/MacOS/SNES9x"
head -c 16 /dev/zero >> "$intel/Contents/MacOS/SNES9x"
xcrun swiftc -I "$products/include" -I "${DERIVED_DATA_PATH:-$PWD/DerivedData}/SourcePackages/checkouts/swift-atomics/Sources/_AtomicsShims/include" -F "$products" -Xlinker -rpath -Xlinker "$app/Contents/Frameworks" \
    Scripts/test-arm64.swift -o "$temp/test"
"$temp/test" "$intel" "$native"
# A core left in Application Support must not replace the bundled one of the same name.
host="$temp/Host.app/Contents"
user_cores="$temp/home/Library/Application Support/OpenEmu/Cores"
mkdir -p "$host/MacOS" "$host/PlugIns/Cores" "$user_cores"
ditto "$app/Contents/PlugIns/Cores/PPSSPP.oecoreplugin" "$host/PlugIns/Cores/PPSSPP.oecoreplugin"
for name in PPSSPP Extra; do
    ditto "$native" "$user_cores/$name.oecoreplugin"
    plutil -replace CFBundleIdentifier -string "org.openemu.$name" "$user_cores/$name.oecoreplugin/Contents/Info.plist"
    plutil -replace CFBundleVersion -string 999 "$user_cores/$name.oecoreplugin/Contents/Info.plist"
done
xcrun swiftc -I "$products/include" -I "${DERIVED_DATA_PATH:-$PWD/DerivedData}/SourcePackages/checkouts/swift-atomics/Sources/_AtomicsShims/include" -F "$products" -Xlinker -rpath -Xlinker "$app/Contents/Frameworks" \
    Scripts/test-bundled-cores.swift -o "$host/MacOS/Host"
CFFIXED_USER_HOME="$temp/home" "$host/MacOS/Host"
for info in "$app"/Contents/PlugIns/Cores/*/Contents/Info.plist; do
    if plutil -extract SUFeedURL raw "$info" > /dev/null 2>&1; then echo "Update feed left in $info" >&2; exit 1; fi
done
xcrun clang -fobjc-arc -F "$products" -framework OpenEmuBase -framework Cocoa \
    -Wl,-rpath,"$app/Contents/Frameworks" PCSXReARMed/SmokeTest.m -o "$temp/smoke"
"$temp/smoke" "$app/Contents/PlugIns/Cores/PCSXReARMed.oecoreplugin" "$temp"
# PS2: without a BIOS this checks init, the Metal target and shutdown. With PS2_BIOS_DIR it boots
# the BIOS (or PS2_GAME) and checks the picture and a save state. The test is signed the way the
# release signs the helper (hardened runtime, allow-jit), so the recompilers run under the same rules.
xcrun clang -fobjc-arc -F "$products" -framework OpenEmuBase -framework Foundation -framework Metal \
    -framework ImageIO -framework CoreGraphics -framework UniformTypeIdentifiers \
    -Wl,-rpath,"$app/Contents/Frameworks" ARMSX2/SmokeTest.m -o "$temp/ps2smoke"
cat > "$temp/runner.entitlements" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>com.apple.security.cs.allow-jit</key><true/>
<key>com.apple.security.cs.disable-library-validation</key><true/>
</dict></plist>
PLIST
codesign -f -s - --options runtime --entitlements "$temp/runner.entitlements" "$temp/ps2smoke"
mkdir -p "$temp/ps2"
# Keep BIOS sidecar files written during startup out of the supplied firmware directory.
if [[ -n ${PS2_BIOS_DIR:-} ]]; then
    ditto "$PS2_BIOS_DIR" "$temp/ps2-bios"
    PS2_BIOS_DIR="$temp/ps2-bios"
fi
"$temp/ps2smoke" "$app/Contents/PlugIns/Cores/ARMSX2.oecoreplugin" "$temp/ps2" \
    ${PS2_BIOS_DIR:+"$PS2_BIOS_DIR" "${PS2_GAME:--}"}
# Libretro cores, on generated test programs (Libretro/make-test-content.py). Every core must start,
# run, save and restore its state, and stop. The NES, DS, 32X, Virtual Boy and
# Saturn programs draw, so those must show a picture; the N64 and GameCube programs only exercise startup, OpenGL and save states.
xcrun clang -fobjc-arc -F "$products" -framework OpenEmuBase -framework Foundation -framework OpenGL \
    -framework ImageIO -framework CoreGraphics -framework UniformTypeIdentifiers -Wno-deprecated-declarations \
    -Wl,-rpath,"$app/Contents/Frameworks" Libretro/SmokeTest.m -o "$temp/lrsmoke"
codesign -f -s - --options runtime --entitlements "$temp/runner.entitlements" "$temp/lrsmoke"
python3 -I Libretro/make-test-content.py "$temp/content" >/dev/null
mkdir -p "$temp/bios"
run_core() {
    local core=$1 system=$2 game=$3
    mkdir -p "$temp/$core"
    "$temp/lrsmoke" "$app/Contents/PlugIns/Cores/$core.oecoreplugin" "openemu.system.$system" "$temp/$core" \
        "$temp/bios" "$temp/content/$game" 3 2>/dev/null | tail -2
}
SMOKE_EXPECT_PICTURE=1 run_core Mesen nes test.nes
SMOKE_EXPECT_PICTURE=1 run_core melonDS nds test.nds
SMOKE_EXPECT_PICTURE=1 run_core PicoDrive 32x test.32x
SMOKE_EXPECT_PICTURE=1 run_core BeetleVB vb test.vb
# Saturn: a generated stand-in BIOS draws. The disc header selects two multitaps.
mkdir -p "$temp/BeetleSaturn"
saturn_test() {
    SMOKE_EXPECT_PICTURE=1 SMOKE_HEADER_FILE="$temp/content/saturn/saturn.bin" "$temp/lrsmoke" \
        "$app/Contents/PlugIns/Cores/BeetleSaturn.oecoreplugin" openemu.system.saturn "$temp/BeetleSaturn" \
        "$temp/content/saturn" "$temp/content/$1" 3 2>/dev/null | tail -2
}
saturn_test saturn/saturn.cue
run_core Mupen64PlusNext n64 test.z64
run_core Dolphin gc test.dol
# Real Xbox tests use the plug-in's firmware allowlist and a fresh HDD, EEPROM and cache.
xemu="$app/Contents/PlugIns/Cores/Xemu.oecoreplugin"
mkdir -p "$temp/xbox-bios" "$temp/Xemu"
if [[ -n ${XBOX_BIOS_DIR:-} || -n ${XBOX_GAME:-} ]]; then
    : "${XBOX_BIOS_DIR:?Set XBOX_BIOS_DIR}" "${XBOX_GAME:?Set XBOX_GAME}"
    python3 -I - "$xemu/Contents/Info.plist" "$XBOX_BIOS_DIR" "$temp/xbox-bios" <<'PYTHON'
import hashlib, plistlib, shutil, sys
from pathlib import Path
info, source, target = map(Path, sys.argv[1:])
files = plistlib.loads(info.read_bytes())['OEGameCoreOptions']['openemu.system.xbox']['OERequiredFiles']
for f in files:
    for path in sorted(source.rglob('*.bin'), reverse=True):
        if path.stat().st_size != f['Size']:
            continue
        if hashlib.md5(path.read_bytes()).hexdigest() in [f['MD5']] + f.get('AlternateMD5', []):
            shutil.copyfile(path, target/f['Name'])
            break
    else:
        sys.exit('Missing or unrecognized ' + f['Description'])
PYTHON
    xbox_game="$XBOX_GAME"
    xbox_seconds=40
else
    echo "Xbox firmware and game not supplied. Testing initialization only."
    head -c 512 /dev/zero > "$temp/xbox-bios/mcpx_1.0.bin"
    head -c 1048576 /dev/zero > "$temp/xbox-bios/Complex_4627.bin"
    xbox_game="$temp/content/test.xiso"
    python3 -I -c 'import sys; d = bytearray(0x20000); d[0x10000:0x10014] = b"MICROSOFT*XBOX*MEDIA"; open(sys.argv[1], "wb").write(d)' "$xbox_game"
    xbox_seconds=3
fi
SMOKE_EXPECT_PICTURE=1 "$temp/lrsmoke" "$xemu" openemu.system.xbox "$temp/Xemu" "$temp/xbox-bios" \
    "$xbox_game" "$xbox_seconds" ${XBOX_SNAPSHOT:+"$XBOX_SNAPSHOT"}
if command -v chdman >/dev/null; then
    cp "$temp/PSX.EXE" "$temp/content/"
    python3 -I Scripts/make-disc-tests.py "$temp/content" > /dev/null
    xcrun clang -fmodules -fobjc-arc -F "$products" -framework OpenEmuSystem -framework Cocoa \
        -Wl,-rpath,"$app/Contents/Frameworks" Scripts/TestDiscImport.m -o "$temp/disc-import"
    "$temp/disc-import" "$app/Contents/PlugIns/Systems" "$temp/content" ${XBOX_GAME:+"$XBOX_GAME"}
    "$temp/smoke" "$app/Contents/PlugIns/Cores/PCSXReARMed.oecoreplugin" "$temp" "$temp/content/psx.chd"
    SMOKE_EXPECT_PICTURE=1 run_core PPSSPP psp psp.iso
    SMOKE_EXPECT_PICTURE=1 run_core PPSSPP psp psp.cso
    SMOKE_EXPECT_PICTURE=1 run_core Flycast dc dc.chd
    saturn_test saturn.chd
    if [[ -n ${PS2_BIOS_DIR:-} ]]; then
        for disc in ps2 dvd; do
            "$temp/ps2smoke" "$app/Contents/PlugIns/Cores/ARMSX2.oecoreplugin" "$temp/ps2" \
                "$PS2_BIOS_DIR" "$temp/content/$disc.chd"
        done
    fi
else
    echo "chdman unavailable, skipping compressed disc tests"
    SMOKE_EXPECT_PICTURE=1 run_core PPSSPP psp psp.elf
    run_core Flycast dc test.elf
fi
echo "TEST OK"
