import Foundation
import OpenEmuKit

// Exercise the same registration path used at startup. An Intel-only
// user core must not shadow the native bundled core with the same name.
let intel = URL(fileURLWithPath: CommandLine.arguments[1])
let native = URL(fileURLWithPath: CommandLine.arguments[2])
do {
    _ = try OECorePlugin.plugin(bundleAtURL: intel)
    fatalError("Accepted Intel-only core")
} catch CocoaError.executableArchitectureMismatch {
    precondition(FileManager.default.fileExists(atPath: intel.path))
}
// Both core and system registration must reject incompatible bundles before loading code.
for (ext, isCore) in [("oecoreplugin", true), ("oesystemplugin", false)] {
    let future = intel.deletingLastPathComponent().appendingPathComponent("Future." + ext)
    try FileManager.default.copyItem(at: intel, to: future)
    let plist = future.appendingPathComponent("Contents/Info.plist")
    let info = NSMutableDictionary(contentsOf: plist)!
    info["LSMinimumSystemVersion"] = "999.0"
    info["CFBundleIdentifier"] = "org.openemu.Future." + ext
    precondition(info.write(to: plist, atomically: true))
    try Data(contentsOf: native.appendingPathComponent("Contents/MacOS/SNES9x"))
        .write(to: future.appendingPathComponent("Contents/MacOS/SNES9x"))
    do {
        if isCore { _ = try OECorePlugin.plugin(bundleAtURL: future) }
        else { _ = try OESystemPlugin.plugin(bundleAtURL: future) }
        fatalError("Accepted a plug-in requiring a newer macOS")
    } catch CocoaError.executableRuntimeMismatch {}
}
guard let plugin = try OECorePlugin.plugin(bundleAtURL: native),
      plugin.controller != nil, plugin.gameCoreClass != nil else {
    fatalError("Could not load the native core")
}
print("Loaded \(plugin.displayName) \(plugin.version)")

// Every bundled core must register and load its game core class natively.
let cores = try FileManager.default.contentsOfDirectory(at: native.deletingLastPathComponent(),
                                                        includingPropertiesForKeys: nil)
    .filter { $0.pathExtension == OECorePlugin.pluginExtension }
    .sorted { $0.lastPathComponent < $1.lastPathComponent }
precondition(cores.count == 14, "Expected the 14 bundled cores, found \(cores.count)")
var supported = Set<String>()
for url in cores {
    guard let core = try OECorePlugin.plugin(bundleAtURL: url),
          !core.systemIdentifiers.isEmpty, core.gameCoreClass != nil else {
        fatalError("Could not load " + url.lastPathComponent)
    }
    for identifier in core.systemIdentifiers {
        precondition(supported.insert(identifier).inserted, "Duplicate core for \(identifier)")
    }
    print("Loaded \(core.displayName) \(core.version)")
}

let systemsFolder = native.deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("Systems")
let systems = try FileManager.default.contentsOfDirectory(at: systemsFolder, includingPropertiesForKeys: nil)
    .filter { $0.pathExtension == "oesystemplugin" }
let identifiers = systems.compactMap { Bundle(url: $0)?.infoDictionary?["OESystemIdentifier"] as? String }
precondition(systems.count == 19 && identifiers.count == systems.count && Set(identifiers) == supported,
             "System plug-ins and core support differ")
print("Verified one core per system across \(systems.count) systems")
