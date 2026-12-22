import Foundation
import OpenEmuKit

// Runs inside a small app bundle holding PPSSPP, with a home folder whose Application Support has another
// "PPSSPP" with a higher version and a core the app doesn't bundle.
OECorePlugin.registerClass()
let cores = OECorePlugin.allPlugins
let psp = cores.filter { $0.bundleIdentifier == "org.openemu.PPSSPP" }
precondition(psp.count == 1 && psp[0].url.path.hasPrefix(Bundle.main.bundlePath),
             "The bundled PPSSPP was replaced: \(psp)")
precondition(psp[0].systemIdentifiers == ["openemu.system.psp"])
precondition(cores.contains { $0.bundleIdentifier == "org.openemu.Extra" }, "User-installed cores were not loaded")
print("Bundled PPSSPP wins over the copy in Application Support")
