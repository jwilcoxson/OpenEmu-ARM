#!/bin/bash
# Builds a distributable arm64 OpenEmu: the app from build-arm64.sh, signed with Developer ID,
# notarized by Apple and stapled, packed in a DMG.
#
#   Scripts/release-arm64.sh               build everything, then release
#   SKIP_BUILD=1 Scripts/release-arm64.sh  release the app already in DerivedData
#
# build-arm64.sh assembles the app after xcodebuild (it adds the cores and strips other
# architectures), so this script wraps that app in an .xcarchive and lets Xcode sign and notarize
# it. Signing goes through Xcode's account (team T99TY8STKT, cloud-managed Developer ID
# certificate); Xcode must be signed in to that team. No local certificate or notarytool profile.
# Writes build/release/ (archive and logs) and dist/OpenEmu-ARM-<version>.dmg. The version
# (yyyymmdd.x.y) is CFBundleShortVersionString in OpenEmu/OpenEmu-Info.plist.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
team=T99TY8STKT
stamp=$(date +%Y%m%d-%H%M%S)
work=$root/build/release/$stamp
out=$root/dist
built=${DERIVED_DATA_PATH:-$root/DerivedData}/Build/Products/Release/OpenEmu.app

step() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }
fail() { printf '\033[31merror:\033[0m %s\n' "$*" >&2; exit 1; }
macho() { [[ $(file -b "$1") == Mach-O* ]]; }

if [[ ${SKIP_BUILD:-0} != 1 ]]; then
    step "Building OpenEmu and every core for arm64"
    mkdir -p "$work"
    Scripts/build-arm64.sh > "$work/build.log" 2>&1 || { tail -30 "$work/build.log"; fail "Build failed: $work/build.log"; }
    Scripts/test-arm64.sh > "$work/test.log" 2>&1 || { tail -30 "$work/test.log"; fail "Tests failed: $work/test.log"; }
fi
[[ -d $built ]] || fail "No app at $built: run without SKIP_BUILD."

if LC_ALL=C grep -aFq 'PASS existing game' "$built/Contents/MacOS/OpenEmu"; then
    fail "Rebuild without Phase 0 instrumentation before release."
fi
version=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$built/Contents/Info.plist")
build=$(/usr/libexec/PlistBuddy -c "Print CFBundleVersion" "$built/Contents/Info.plist")
name=OpenEmu-ARM-$version
archive=$work/OpenEmu.xcarchive
app=$archive/Products/Applications/OpenEmu.app
mkdir -p "$archive/Products/Applications" "$out"
ditto "$built" "$app"

step "Preparing signatures (hardened runtime, no debug entitlements)"
# The app and the helper load cores, which may be signed by other teams (downloads, imports).
cat > "$work/core-host.entitlements" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>com.apple.security.cs.disable-library-validation</key><true/>
</dict></plist>
PLIST
# The helper runs the cores; the recompilers of ARMSX2, Dolphin, Flycast, melonDS, PPSSPP and xemu (QEMU's
# TCG) write code to MAP_JIT memory.
cat > "$work/core-runner.entitlements" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>com.apple.security.cs.disable-library-validation</key><true/>
<key>com.apple.security.cs.allow-jit</key><true/>
</dict></plist>
PLIST
# Re-sign inside out so each signature seals its already signed contents. Each keeps
# its own entitlements; get-task-allow is removed everywhere (notarization rejects it).
sign() {
    local target=$1 ents=$work/current.entitlements
    if codesign -d --entitlements - --xml "$target" > "$ents" 2>/dev/null && [[ -s $ents ]]; then
        plutil -remove com.apple.security.get-task-allow "$ents" 2>/dev/null || true
        codesign --force --sign - --options runtime --timestamp=none --entitlements "$ents" "$target"
    else
        codesign --force --sign - --options runtime --timestamp=none "$target"
    fi
}
# Loose code first: dylibs, plug-in .so files and the helper executables.
while IFS= read -r -d '' f; do
    macho "$f" || continue
    dir=$(dirname "$f")
    if [[ $(basename "$f") == OpenEmuHelperApp ]]; then
        codesign --force --sign - --options runtime --timestamp=none \
            --entitlements "$work/core-runner.entitlements" "$f"
    elif [[ $f == "$app/Contents/MacOS/OpenEmu" ]]; then
        :   # sealed with the app below
    elif [[ $dir == */Contents/MacOS ]] && \
         [[ $(/usr/libexec/PlistBuddy -c "Print CFBundleExecutable" "${dir%/MacOS}/Info.plist" 2>/dev/null) == $(basename "$f") ]]; then
        :   # a bundle's main executable is signed with its bundle
    elif [[ $dir == *.framework/Versions/* && $(basename "$f") == $(basename "${dir%/Versions/*}" .framework) ]]; then
        :   # a framework's binary is signed with the framework
    else
        sign "$f"
    fi
done < <(find "$app/Contents" -type f -print0)
# Then bundles, deepest first.
find "$app/Contents" -type d \( -name '*.framework' -o -name '*.app' -o -name '*.xpc' \
        -o -name '*.oecoreplugin' -o -name '*.oesystemplugin' -o -name '*.bundle' -o -name '*.appex' \) \
    | awk -F/ '{ print NF "\t" $0 }' | sort -rn | cut -f2- | while IFS= read -r bundle; do
    [[ -L $bundle ]] || sign "$bundle"
done
codesign --force --sign - --options runtime --timestamp=none \
    --entitlements "$work/core-host.entitlements" "$app"
codesign --verify --deep --strict "$app" || fail "The prepared app does not verify."

cat > "$archive/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>ApplicationProperties</key><dict>
    <key>ApplicationPath</key><string>Applications/OpenEmu.app</string>
    <key>Architectures</key><array><string>arm64</string></array>
    <key>CFBundleIdentifier</key><string>$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" "$app/Contents/Info.plist")</string>
    <key>CFBundleShortVersionString</key><string>$version</string>
    <key>CFBundleVersion</key><string>$build</string>
    <key>SigningIdentity</key><string>-</string>
    <key>Team</key><string>$team</string>
</dict>
<key>ArchiveVersion</key><integer>2</integer>
<key>CreationDate</key><date>$(date -u +%Y-%m-%dT%H:%M:%SZ)</date>
<key>Name</key><string>OpenEmu</string>
<key>SchemeName</key><string>OpenEmu</string>
</dict></plist>
PLIST

cat > "$work/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>developer-id</string>
<key>destination</key><string>upload</string>
<key>signingStyle</key><string>automatic</string>
<key>teamID</key><string>$team</string>
</dict></plist>
PLIST

step "Signing with Developer ID and uploading for notarization"
xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist "$work/ExportOptions.plist" \
    -exportPath "$work/export" -allowProvisioningUpdates > "$work/export.log" 2>&1 \
    || { tail -30 "$work/export.log"; fail "Export failed: $work/export.log"; }

step "Waiting for Apple to notarize (usually a few minutes)"
deadline=$((SECONDS + 3600))
until xcodebuild -exportNotarizedApp -archivePath "$archive" -exportPath "$work/notarized" \
        > "$work/notarized.log" 2>&1; do
    if grep -qiE "invalid|rejected" "$work/notarized.log"; then
        cat "$work/notarized.log"; fail "Notarization was rejected."
    fi
    if grep -qiE "does not exist|no such file|not signed in|authentication|credentials|expired|unable to load|failed to load archive" "$work/notarized.log"; then
        cat "$work/notarized.log"; fail "exportNotarizedApp failed: $work/notarized.log"
    fi
    (( SECONDS < deadline )) || { cat "$work/notarized.log"; fail "Notarization didn't finish within an hour."; }
    sleep 30
done

final=$work/notarized/OpenEmu.app
step "Verifying"
xcrun stapler validate "$final" > /dev/null || fail "The notarized app has no stapled ticket."
spctl --assess --type execute "$final" || fail "Gatekeeper rejects the app."
codesign --verify --deep --strict "$final" || fail "The app's signature does not verify."
codesign -d --entitlements - "$final" 2>/dev/null | grep -q get-task-allow && fail "get-task-allow shipped."
while IFS= read -r -d '' f; do
    if macho "$f" && [[ $(lipo -archs "$f") != arm64 ]]; then fail "Not pure arm64: $f"; fi
done < <(find "$final" -type f -print0)
echo "OpenEmu ARM $version ($build), $(find "$final/Contents/PlugIns/Cores" -maxdepth 1 -name '*.oecoreplugin' | wc -l | tr -d ' ') cores, arm64 only"

step "Making the DMG"
stage=$work/dmg && mkdir -p "$stage"
ditto "$final" "$stage/OpenEmu.app"
ln -s /Applications "$stage/Applications"
hdiutil create -quiet -volname "OpenEmu ARM $version" -srcfolder "$stage" -fs HFS+ -format UDZO "$out/$name.dmg"
hdiutil verify -quiet "$out/$name.dmg"
step "Built $out/$name.dmg ($(du -h "$out/$name.dmg" | cut -f1))"
