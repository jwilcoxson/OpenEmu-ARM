#!/bin/bash
# Local packaging probe only. No developer account changes or uploads.
set -euo pipefail
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
bundle="$dir/Baseline.appex"
mkdir -p "$bundle/Contents/MacOS"
cat >"$dir/Probe.swift" <<'SWIFT'
import WidgetKit
import SwiftUI
struct Entry: TimelineEntry { let date = Date() }
struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry() }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Entry()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: [Entry()], policy: .never))
    }
}
@main struct Probe: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Probe", provider: Provider()) { _ in Text("Baseline") }
    }
}
SWIFT
cat > "$bundle/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>org.openemu.OpenEmu.BaselineProbe</string>
<key>CFBundleExecutable</key><string>Baseline</string>
<key>CFBundlePackageType</key><string>XPC!</string>
<key>CFBundleVersion</key><string>1</string>
<key>NSExtension</key><dict><key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string></dict>
</dict></plist>
PLIST
xcrun swiftc -parse-as-library -application-extension -target arm64-apple-macos27.0 \
    "$dir/Probe.swift" -o "$bundle/Contents/MacOS/Baseline"
codesign --options runtime --timestamp=none -s "${PROBE_IDENTITY:--}" "$bundle"
codesign --verify --strict "$bundle"
codesign -dv "$bundle" 2>&1 | grep -E '^Signature=|^Authority='
