#if PHASE0_TEST
import AppKit
import os

/// Compiled only by the isolated window test. No global input or screen recording.
@MainActor
enum WindowBaseline {
    static func run(_ delegate: AppDelegate) async {
        guard let home = ProcessInfo.processInfo.environment["PHASE0_HOME"],
              let library = OELibraryDatabase.default,
              library.databaseFolderURL.resolvingSymlinksInPath().path == home + "/Library/Game" else {
            fail("unexpected library")
        }
        let fixture = URL(fileURLWithPath: home + "/Baseline.nes")
        NSApp.activate(ignoringOtherApps: true)
        let game: OEDBGame
        if let existing = try? OEDBGame.game(withURL: fixture, in: library.mainThreadContext) {
            game = existing
            print("PASS existing game")
        } else {
            let imported: NSManagedObjectID? = await withCheckedContinuation { continuation in
                if !library.importer.importItem(at: fixture, withCompletionHandler: { id in
                    continuation.resume(returning: id)
                }) { continuation.resume(returning: nil) }
            }
            guard let imported, let added = OEDBRom.object(with: imported, in: library.mainThreadContext)?.game else {
                fail("import")
            }
            game = added
        }
        delegate.mainWindowController.startGame(game)
        await wait("launch") { current?.rom?.game == game && NSApp.isActive }
        guard let document = current else { fail("document") }
        await wait("red frame") { matches(document, green: false) }
        guard let sample = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 256, pixelsHigh: 240,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
            let context = NSGraphicsContext(bitmapImageRep: sample)?.cgContext else { fail("control frame") }
        let bounds = CGRect(x: 0, y: 0, width: 256, height: 240)
        context.setFillColor(NSColor.red.cgColor)
        context.fill(bounds)
        guard matches(sample, green: false) else { fail("control frame") }
        context.setFillColor(NSColor.black.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: 80, height: 240))
        guard !matches(sample, green: false) else { fail("clipped frame") }
        context.fill(bounds)
        guard !matches(sample, green: false) else { fail("blank frame") }
        print("PASS negative controls")
        document.quickSave(nil)
        await wait("save") { document.rom.quickSaveState(inSlot: 0) != nil && !document.isEmulationPaused }
        try? await Task.sleep(for: .seconds(1))
        guard let window = NSApp.keyWindow, NSApp.isActive else { fail("foreground") }
        guard document.handleKeyboardEvents, document.handleEvents else { fail("input focus") }
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, characters: "a", charactersIgnoringModifiers: "a", isARepeat: false,
                keyCode: 0) else { fail("input") }
            if type == .keyDown { os_signpost(.event, log: log, name: "FixtureInput") }
            NSApp.postEvent(event, atStart: false)
            if type == .keyDown {
                for _ in 0..<250 {
                    if matches(document, green: true) { break }
                    try? await Task.sleep(for: .milliseconds(8))
                }
                guard matches(document, green: true) else { fail("green frame") }
                os_signpost(.event, log: log, name: "GreenObserved")
                print("PASS green frame")
            }
        }
        document.quickLoad(nil)
        await wait("restored red frame") { matches(document, green: false) }
        try? await Task.sleep(for: .seconds(4))
        document.performClose(nil)
        await wait("close") { current == nil }
        print("PHASE0 PASS")
        fflush(stdout)
        NSApp.terminate(nil)
    }

    private static let log = OSLog(subsystem: "org.openemu.baseline", category: .pointsOfInterest)
    private static var current: OEGameDocument? {
        NSDocumentController.shared.documents.compactMap { $0 as? OEGameDocument }.first
    }

    private static func wait(_ step: String, until condition: () -> Bool) async {
        for _ in 0..<80 {
            if condition() { print("PASS", step); fflush(stdout); return }
            try? await Task.sleep(for: .milliseconds(150))
        }
        fail(step)
    }

    private static func fail(_ step: String) -> Never {
        print("FAIL", step)
        exit(1)
    }

    private static func matches(_ document: OEGameDocument, green: Bool) -> Bool {
        guard !document.isEmulationPaused, let image = document.screenshot(),
              let frame = image.representations.first as? NSBitmapImageRep else { return false }
        return matches(frame, green: green)
    }

    private static func matches(_ frame: NSBitmapImageRep, green: Bool) -> Bool {
        guard frame.pixelsWide >= 128, frame.pixelsHigh >= 100 else { return false }
        // Sample the center and four quadrants of the filtered output.
        for (x, y) in [(2, 2), (1, 1), (1, 3), (3, 1), (3, 3)] {
            guard let color = frame.colorAt(x: frame.pixelsWide * x / 4, y: frame.pixelsHigh * y / 4)?
                .usingColorSpace(.deviceRGB) else { return false }
            let delta = color.greenComponent - color.redComponent
            if (green ? delta : -delta) < 0.25 { return false }
        }
        return true
    }
}
#endif
