import SwiftUI

struct LibrarySettingsView: View {
    
    @AppStorage(OECopyToLibraryKey) private var copyToLibrary = true
    @AppStorage(OEAutomaticallyGetInfoKey) private var automaticallyGetInfo = true
    @State private var location = LibraryLocationModel()
    @State private var isConfirmingMove = false
    
    var body: some View {
        Form {
            Section {
                LabeledContent(localized("Game Library Folder Location:")) {
                    Text(verbatim: location.displayPath)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(location.displayPath)
                }
                HStack {
                    Spacer()
                    if !location.isDefault {
                        Button(localized("Move to Default Location"), action: location.moveToDefault)
                    }
                    Button(localized("Move...")) { isConfirmingMove = true }
                }
            }
            Section(localized("Organization Methods:")) {
                Toggle(localized("Copy files to Game Library folder when adding to library"), isOn: $copyToLibrary)
                Toggle(localized("Automatically lookup game information & artwork"), isOn: $automaticallyGetInfo)
            }
            Section {
                LabeledContent(localized("Reset all dialog warnings:")) {
                    Button(localized("Reset Warnings"), action: OEAlert.resetSuppressedWarnings)
                }
            }
            Section(localized("Available Libraries:")) {
                AvailableSystemsList()
                    .frame(height: 200)
            }
        }
        .settingsForm()
        .alert(NSLocalizedString("Moving the Game Library is not recommended", comment: "Message headline (attempted to change location of library)"), isPresented: $isConfirmingMove) {
            Button(NSLocalizedString("Cancel", comment: ""), role: .cancel) {}
            Button(NSLocalizedString("I understand the risks", comment: "OK button (attempted to change location of library)"), role: .destructive, action: location.chooseFolder)
        } message: {
            Text(verbatim: NSLocalizedString("ALERT_MOVE_LIBRARY_HTML", comment: "Message text (attempted to change location of library, HTML)").strippingHTML)
        }
    }
}

@Observable
final class LibraryLocationModel {
    
    private(set) var url = OELibraryDatabase.default?.databaseFolderURL
    @ObservationIgnored private let tokens = NotificationTokens()
    
    init() {
        tokens.observe(.libraryLocationDidChange) { [weak self] _ in self?.refresh() }
    }
    
    var displayPath: String {
        (url?.path(percentEncoded: false) as NSString?)?.abbreviatingWithTildeInPath ?? ""
    }
    
    var isDefault: Bool {
        guard let path = UserDefaults.standard.string(forKey: OELibraryDatabase.defaultDatabasePathKey) else { return true }
        return url == URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
    }
    
    func moveToDefault() {
        OELibraryDatabase.default?.moveGameLibraryToDefaultLocation()
        refresh()
    }
    
    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        OELibraryDatabase.default?.moveGameLibrary(to: url)
        refresh()
    }
    
    private func refresh() {
        url = OELibraryDatabase.default?.databaseFolderURL
    }
}

extension OEAlert {
    
    static func resetSuppressedWarnings() {
        [
            OEDeleteGameAlertSuppressionKey,
            OEDeleteSaveStateAlertSuppressionKey,
            OEDeleteScreenshotAlertSuppressionKey,
            OERemoveCollectionAlertSuppressionKey,
            OERemoveGameFromCollectionAlertSuppressionKey,
            OERemoveGameFromLibraryAlertSuppressionKey,
            OERenameSpecialSaveStateAlertSuppressionKey,
            OELoadAutoSaveAlertSuppressionKey,
            OEDownloadRomWarningSuppressionKey,
            OESaveGameAlertSuppressionKey,
            OEResetSystemAlertSuppressionKey,
            OEStopEmulationAlertSuppressionKey,
            OEChangeCoreAlertSuppressionKey,
            OEAutoSwitchCoreAlertSuppressionKey,
            OEGameCoreGlitchesSuppressionKey,
            OEDeleteShaderPresetAlertSuppressionKey,
        ].forEach(UserDefaults.standard.removeObject(forKey:))
    }
}

extension String {
    /// The plain text of a localized HTML message.
    var strippingHTML: String {
        guard let text = NSAttributedString(html: Data(utf8), options: [.characterEncoding: String.Encoding.utf8.rawValue], documentAttributes: nil) else { return self }
        return text.string.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
