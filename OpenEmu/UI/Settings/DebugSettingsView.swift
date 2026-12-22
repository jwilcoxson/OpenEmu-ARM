import SwiftUI
import OpenEmuSystem
import OpenEmuKit

/// Hidden options, reached with the key sequence in `PreferencesWindowController`.
struct DebugSettingsView: View {
    
    var body: some View {
        Form {
            ForEach(DebugOption.groups, id: \.title) { group in
                Section(localized(group.title, in: .debug)) {
                    ForEach(group.options.indices, id: \.self) { DebugOptionRow(option: group.options[$0]) }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 540, height: 500)
    }
}

private enum DebugOption {
    
    case toggle(String, key: String)
    case choice(String, key: String, options: [(String, AnyHashable)], onChange: () -> Void = {})
    case number(String, key: String, range: ClosedRange<Double>)
    case color(String, key: String)
    case button(String, action: () -> Void)
    
    struct Group {
        let title: String
        let options: [DebugOption]
    }
    
    static let groups: [Group] = [
        Group(title: "General", options: [
            .toggle("Debug Mode", key: PreferencesWindowController.debugModeKey),
            .toggle("Setup Assistant has finished", key: WelcomeController.hasFinishedKey),
            .choice("Region:", key: OELocalizationHelper.OERegionKey, options: [
                ("Auto (region)", -1), ("North America", 0), ("Japan", 1), ("Europe", 2), ("Other", 3),
            ]) {
                NotificationCenter.default.post(name: .OEDBSystemAvailabilityDidChange, object: nil)
            },
            .choice("Run games using:", key: OEGameCoreManagerModePreferenceKey, options: [
                ("XPC", OEXPCGameCoreManager.className()), ("Background Thread", OEThreadGameCoreManager.className()),
            ]),
            .choice("Appearance:", key: OEAppearance.Application.key, options: [
                ("System", OEAppearance.Application.system.rawValue),
                ("Dark (default)", OEAppearance.Application.dark.rawValue),
                ("Light", OEAppearance.Application.light.rawValue),
            ]),
        ]),
        Group(title: "Library Window", options: [
            .toggle("Manually choose system on import", key: OEImportManualSystems),
            .toggle("Show autosave states in save state category", key: OEDBSaveStatesMedia.showsAutoSavesKey),
            .toggle("Show quicksave states in save state category", key: OEDBSaveStatesMedia.showsQuickSavesKey),
            .button("Reset main window size", action: DebugActions.resetMainWindow),
            .button("Toggle game scanner view") {
                NotificationCenter.default.post(name: .toggleImportPanel, object: nil)
            },
        ]),
        Group(title: "HUD Bar / Gameplay", options: [
            .toggle("Show notifications during gameplay", key: GameNotificationModel.showsNotificationsKey),
            .toggle("Use quicksave slots", key: OEDBSaveState.useQuickSaveSlotsKey),
            .toggle("Show quicksave in menu", key: GameControlsBar.showsQuickSaveStateKey),
            .toggle("Show autosave in menu", key: GameControlsBar.showsAutoSaveStateKey),
            .toggle("Show audio output device in menu", key: GameControlsBar.showsAudioOutputKey),
            .toggle("Take screenshots in native size", key: OETakeNativeScreenshots),
            .toggle("Disable aspect ratio correction in screenshots", key: OEScreenshotAspectRatioCorrectionDisabled),
            .toggle("Change scale menu unit from points to pixels", key: OEPopoutGameWindowTreatScaleFactorAsPixels),
            .toggle("Enable adaptive sync for supported displays (full screen)", key: OEAdaptiveSyncEnabledKey),
            .color("Game View Background color:", key: OEPopoutGameWindowBackgroundColorKey),
        ]),
        Group(title: "Controls Setup", options: [
            .toggle("Select first field after setting the last", key: ControlsModel.selectionRollsOverKey),
            .choice("Read controllers using (after reopening OpenEmu):", key: ControllerInput.key, options: [
                ("HID", -1), ("Game Controller", ControllerInput.gameController.rawValue),
                ("HID, without battery and vibration", ControllerInput.hidOnly.rawValue),
            ]),
            .toggle("Log HID Events", key: "logsHIDEvents"),
            .toggle("Log Keyboard Events", key: "logsHIDEventsNoKeyboard"),
            .toggle("Show all special keys", key: OEPrefControlsShowAllGlobalKeys),
            .number("Threshold for analog controls bound to buttons:", key: "OESystemResponderADCThreshold", range: 0.01...0.99),
        ]),
        Group(title: "Save States", options: [
            .button("Set default save states directory") {
                UserDefaults.standard.removeObject(forKey: OELibraryDatabase.saveStateFolderURLKey)
            },
            .button("Cleanup autosave state") { OELibraryDatabase.default?.cleanupAutoSaveStates() },
            .button("Cleanup Save States") { OELibraryDatabase.default?.cleanupSaveStates() },
        ]),
        Group(title: "Shaders", options: [
            .button("Clear shader cache") {
                if let url = OEShaderStore.shared.shadersCachePath { try? FileManager.default.removeItem(at: url) }
            },
            .button("Download additional shaders") { Task { await DebugActions.downloadShaders() } },
            .button("Reveal user shader folder") {
                if let url = OEShaderStore.shared.userShadersPath { NSWorkspace.shared.open(url) }
            },
        ]),
        Group(title: "OpenVGDB", options: [
            .button("Update OpenVGDB", action: DebugActions.updateOpenVGDB),
        ]),
        Group(title: "Database Actions", options: [
            .button("Delete useless image objects") { OELibraryDatabase.default?.removeUselessImages() },
            .button("Delete artwork that can be downloaded") { OELibraryDatabase.default?.removeArtworkWithRemoteBacking() },
            .button("Sync games without artwork") { OELibraryDatabase.default?.syncGamesWithoutArtwork() },
            .button("Download missing artwork…") { OELibraryDatabase.default?.downloadMissingArtwork() },
            .button("Remove untracked artwork files") { OELibraryDatabase.default?.removeUntrackedImageFiles() },
            .button("Cleanup rom hashes") { OELibraryDatabase.default?.cleanupHashes() },
            .button("Remove duplicated roms") { OELibraryDatabase.default?.removeDuplicatedRoms() },
            .button("Cancel cover sync for all games") { OELibraryDatabase.default?.cancelCoverArtSync() },
            .button("Perform Sanity Check on Database") { OELibraryDatabase.default?.sanityCheck() },
        ]),
    ]
}

private struct DebugOptionRow: View {
    
    let option: DebugOption
    /// Bumped after each write, so rows read their setting again.
    @State private var revision = 0
    
    private var defaults: UserDefaults { .standard }
    
    var body: some View {
        let _ = revision
        switch option {
        case let .toggle(label, key):
            Toggle(localized(label, in: .debug), isOn: binding(get: { defaults.bool(forKey: key) }, set: { defaults.set($0, forKey: key) }))
        case let .choice(label, key, options, onChange):
            Picker(localized(label, in: .debug), selection: binding(get: { selection(key, options) }, set: { index in
                // -1 stands for "no preference".
                if options[index].1 == AnyHashable(-1) {
                    defaults.removeObject(forKey: key)
                } else {
                    defaults.set(options[index].1.base, forKey: key)
                }
                onChange()
            })) {
                ForEach(options.indices, id: \.self) { Text(verbatim: localized(options[$0].0, in: .debug)).tag($0) }
            }
        case let .number(label, key, range):
            TextField(localized(label, in: .debug), value: binding(get: { defaults.double(forKey: key) }, set: {
                defaults.set(min(max($0, range.lowerBound), range.upperBound), forKey: key)
            }), format: .number.precision(.fractionLength(0...2)))
        case let .color(label, key):
            ColorPicker(localized(label, in: .debug), selection: binding(get: {
                Color(nsColor: defaults.string(forKey: key).flatMap { NSColor(from: $0) } ?? .black)
            }, set: {
                defaults.set(NSColor($0).usingColorSpace(.sRGB)?.hexString ?? "#000000", forKey: key)
            }), supportsOpacity: false)
        case let .button(label, action):
            Button(localized(label, in: .debug), action: action)
        }
    }
    
    private func selection(_ key: String, _ options: [(String, AnyHashable)]) -> Int {
        let value = defaults.object(forKey: key) as? AnyHashable
        return options.firstIndex { $0.1 == value } ?? 0
    }
    
    private func binding<Value>(get: @escaping () -> Value, set: @escaping (Value) -> Void) -> Binding<Value> {
        Binding(get: get) { set($0); revision += 1 }
    }
}

private enum DebugActions {
    
    static func resetMainWindow() {
        let defaults = UserDefaults.standard
        ["NSWindow Frame LibraryWindow", "NSSplitView Subview Frames OELibraryGamesSplitView", LibraryPaneController.gridSizeKey]
            .forEach(defaults.removeObject(forKey:))
        
        // Matches the content size specified in MainWindow.xib.
        let window = NSApp.windows.first { $0.windowController is MainWindowController }
        window?.setFrame(NSRect(x: 0, y: 0, width: 845, height: 555 + 22), display: false)
        window?.center()
        NotificationCenter.default.post(name: .OELibrarySplitViewResetSidebar, object: nil)
    }
    
    static func updateOpenVGDB() {
        UserDefaults.standard.removeObject(forKey: OpenVGDB.updateCheckKey)
        UserDefaults.standard.removeObject(forKey: OpenVGDB.versionKey)
        OpenVGDB.shared.checkForUpdates { url, version in
            if let url, let version {
                OpenVGDB.shared.install(with: url, version: version)
            }
        }
    }
    
    static func downloadShaders() async {
        struct Release: Decodable { let tag_name: String }
        do {
            var request = URLRequest(url: URL(string: "https://api.github.com/repos/OpenEmu/slang-shaders/releases?page=1&per_page=1")!,
                                     cachePolicy: .reloadIgnoringCacheData, timeoutInterval: 30)
            request.setValue("OpenEmu", forHTTPHeaderField: "User-Agent")
            let (data, _) = try await URLSession.shared.data(for: request)
            guard let tag = try JSONDecoder().decode([Release].self, from: data).first?.tag_name else { return }
            
            let archive = URL(string: "https://github.com/OpenEmu/slang-shaders/releases/download/\(tag)/Shaders-\(tag).zip")!
            let (location, _) = try await URLSession.shared.download(from: archive)
            let folder = FileManager.default.temporaryDirectory
                .appending(components: "org.openemu.OpenEmu", UUID().uuidString, directoryHint: .isDirectory)
            defer { try? FileManager.default.removeItem(at: folder) }
            ArchiveHelper.decompressFileInArchive(at: location, toDirectory: folder)
            for url in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
                ImportOperation.importShaderPlugin(at: url)
            }
        } catch {
            DLog("Could not download shaders: \(error)")
        }
    }
}
