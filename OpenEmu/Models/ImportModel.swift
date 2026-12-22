import AppKit
import OpenEmuSystem
import OpenEmuKit

extension Notification.Name {
    static let toggleImportPanel = Notification.Name("OEGameScannerToggleNotification")
}

/// Follows the importer and the game database download for the panel under the sidebar.
@Observable
final class ImportModel: NSObject, ROMImporterDelegate {
    
    /// An import that needs to know which system the file is for.
    struct Issue: Identifiable {
        let operation: ImportOperation
        var isChecked = false
        var id: ObjectIdentifier { ObjectIdentifier(operation) }
    }
    
    enum Phase {
        case downloadingDatabase, running, paused, done
    }
    
    private(set) var isVisible = false
    private(set) var phase = Phase.done
    private(set) var processed = 0
    private(set) var total = 0
    private(set) var downloadProgress = 0.0
    var issues: [Issue] = []
    var isShowingIssues = false
    
    @ObservationIgnored private let database: OELibraryDatabase
    @ObservationIgnored private var failures: [ImportOperation] = []
    @ObservationIgnored private let tokens = NotificationTokens()
    
    private var importer: ROMImporter { database.importer }
    private var hasWork: Bool { importer.totalNumberOfItems != importer.numberOfProcessedItems }
    
    init(database: OELibraryDatabase) {
        self.database = database
        super.init()
        tokens.observe(.GameInfoHelperWillUpdate) { [weak self] _ in
            // The helper says it is updating only after this notification.
            DispatchQueue.main.async {
                self?.update()
                self?.isVisible = true
            }
        }
        tokens.observe(.GameInfoHelperDidChangeUpdateProgress) { [weak self] _ in self?.update() }
        tokens.observe(.GameInfoHelperDidUpdate) { [weak self] _ in
            self?.update()
            self?.hideWhenDone()
        }
        tokens.observe(.toggleImportPanel) { [weak self] _ in
            guard let self else { return }
            if isVisible { hide() } else { isVisible = true }
        }
        importer.delegate = self
        update()
        isVisible = importer.status == .running || OpenVGDB.shared.isUpdating
    }
    
    // MARK: - Status
    
    private func update() {
        downloadProgress = OpenVGDB.shared.downloadProgress
        processed = importer.numberOfProcessedItems
        total = importer.totalNumberOfItems
        phase = if OpenVGDB.shared.isUpdating {
            .downloadingDatabase
        } else {
            switch importer.status {
            case .running: .running
            case .paused: .paused
            default: .done
            }
        }
    }
    
    /// Between 0 and 1.
    var progress: Double {
        phase == .downloadingDatabase ? min(max(downloadProgress, 0), 1) : total > 0 ? min(Double(processed) / Double(total), 1) : 0
    }
    
    var statusText: String {
        switch phase {
        case .downloadingDatabase: NSLocalizedString("Downloading Game DB", comment: "")
        case .running: String(format: NSLocalizedString("Game %ld of %ld", comment: ""), min(processed + 1, total), total)
        case .paused: NSLocalizedString("Scanner Paused", comment: "")
        case .done: NSLocalizedString("Done", comment: "")
        }
    }
    
    private func hide() {
        if issues.isEmpty { isVisible = false }
    }
    
    private func hideWhenDone() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
            if !hasWork, !OpenVGDB.shared.isUpdating { hide() }
        }
    }
    
    // MARK: - Actions
    
    func togglePause() {
        importer.togglePause()
        update()
    }
    
    func confirmCancel() {
        importer.pause()
        update()
        let alert = OEAlert()
        alert.messageText = NSLocalizedString("Do you really want to cancel importation?", comment: "")
        alert.informativeText = NSLocalizedString("This will remove all items from the queue. Items that finished importing will be preserved in your library.", comment: "")
        alert.defaultButtonTitle = NSLocalizedString("Stop", comment: "")
        alert.alternateButtonTitle = NSLocalizedString("Resume", comment: "")
        if alert.runModal() == .alertFirstButtonReturn {
            importer.cancel()
            issues = []
            isShowingIssues = false
            hide()
        } else {
            importer.start()
        }
        update()
    }
    
    /// The systems the listed files could be for.
    var candidateSystems: [OEDBSystem] {
        Set(issues.flatMap { $0.operation.systemIdentifiers })
            .compactMap { OEDBSystem.system(for: $0, in: database.mainThreadContext) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    
    /// Imports the checked files for a system, or drops them from the queue if it is nil.
    func resolveChecked(with systemIdentifier: String?) {
        let checked = issues.filter(\.isChecked).map(\.operation)
        issues.removeAll(where: \.isChecked)
        for operation in checked {
            if let systemIdentifier {
                operation.systemIdentifiers = [systemIdentifier]
                operation.importer.rescheduleOperation(operation)
                operation.completionBlock = nil
                operation.completionHandler = nil
            } else if let file = operation.extractedFileURL {
                try? FileManager.default.removeItem(at: file)
            }
        }
        isShowingIssues = false
        importer.start()
        update()
        if !hasWork { hide() }
    }
    
    // MARK: - ROMImporterDelegate
    
    func romImporterDidStart(_ importer: ROMImporter) {
        // Short imports finish before the panel is worth showing.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [self] in
            guard hasWork else { return }
            update()
            isVisible = true
        }
    }
    
    func romImporterDidCancel(_ importer: ROMImporter) { update() }
    func romImporterDidPause(_ importer: ROMImporter) { update() }
    
    func romImporterDidFinish(_ importer: ROMImporter) {
        update()
        hideWhenDone()
        if !failures.isEmpty {
            ImportFailureReport(failures).present()
            failures = []
        }
    }
    
    func romImporterChangedItemCount(_ importer: ROMImporter) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.update() }
    }
    
    func romImporter(_ importer: ROMImporter, stoppedProcessingItem item: ImportOperation) {
        if let error = item.error {
            let nsError = error as NSError
            if nsError.domain == OEImportErrorDomainResolvable, nsError.code == OEImportErrorCode.multipleSystems.rawValue {
                issues.append(Issue(operation: item))
                isVisible = true
            } else {
                os_log(.debug, log: .import, "Import error: %{public}@", error.localizedDescription)
                if nsError.domain == OEImportErrorDomainFatal || error is OEDiscDescriptorErrors || error is OECUESheetErrors || error is OEDreamcastGDIErrors {
                    failures.append(item)
                }
            }
        }
        update()
    }
}

/// Lists the files that couldn't be imported, grouped by reason.
struct ImportFailureReport {
    
    private enum Reason: Int, CaseIterable {
        case inLibrary, inLibraryUnreachable, noSystem, archived, empty, unreadable, missingFiles, notText, noPermission, badCueSheet, badGDI
        
        var title: String {
            switch self {
            case .inLibrary: NSLocalizedString("Already in library:", comment: "")
            case .inLibraryUnreachable: NSLocalizedString("Already in library, but manually deleted or unreachable:", comment: "")
            case .noSystem: NSLocalizedString("No valid system detected:", comment: "")
            case .archived: NSLocalizedString("Must not be compressed:", comment: "")
            case .empty: NSLocalizedString("Contains no data:", comment: "")
            case .unreadable: NSLocalizedString("Unexpected error:", comment: "")
            case .missingFiles: NSLocalizedString("Missing referenced file:", comment: "")
            case .notText: NSLocalizedString("Not plain text:", comment: "")
            case .noPermission: NSLocalizedString("No permission to open:", comment: "")
            case .badCueSheet: NSLocalizedString("Invalid cue sheet format:", comment: "")
            case .badGDI: NSLocalizedString("Invalid gdi format:", comment: "")
            }
        }
    }
    
    private static let guideURL = URL(string: "https://github.com/OpenEmu/OpenEmu/wiki/User-guide:-Importing")!
    
    let message: String
    
    init(_ operations: [ImportOperation]) {
        var lines: [Reason: [String]] = [:]
        for operation in operations {
            guard let error = operation.error else { continue }
            let file = "\"\(operation.url.lastPathComponent)\""
            let nsError = error as NSError
            let entry: (Reason, String)?
            if nsError.domain == OEImportErrorDomainFatal {
                let location = String(format: NSLocalizedString("\"%@\" in %@", comment: "Import error description: file already imported (first item: filename, second item: system library name)"), operation.url.lastPathComponent, operation.romLocation ?? "")
                entry = switch OEImportErrorCode(rawValue: nsError.code) {
                case .alreadyInDatabase: (.inLibrary, location)
                case .alreadyInDatabaseFileUnreachable: (.inLibraryUnreachable, location)
                case .noSystem: (.noSystem, file)
                case .disallowArchivedFile: (.archived, file)
                case .emptyFile: (.empty, file)
                default: nil
                }
            } else if let error = error as? OEDiscDescriptorErrors {
                let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError
                switch error.code {
                case .unreadableFileError:
                    entry = (.unreadable, file + (underlying.map { "\n\n\($0)" } ?? ""))
                case .missingFilesError:
                    let missing = (underlying?.userInfo[NSFilePathErrorKey] as? NSString)?.lastPathComponent
                    entry = (.missingFiles, file + (missing.map {
                        "\n   - " + String(format: NSLocalizedString("NOT FOUND: \"%@\"", comment: "Import error description: referenced file not found"), $0)
                    } ?? ""))
                case .notPlainTextFileError: entry = (.notText, file)
                case .noPermissionReadFileError: entry = (.noPermission, file)
                @unknown default: entry = nil
                }
            } else if error is OECUESheetErrors {
                entry = (.badCueSheet, file)
            } else if error is OEDreamcastGDIErrors {
                entry = (.badGDI, file)
            } else {
                entry = nil
            }
            if let entry { lines[entry.0, default: []].append("• " + entry.1) }
        }
        if lines[.noPermission] != nil {
            lines[.noPermission]?.append("\n" + NSLocalizedString("Choose Apple menu  > System Preferences, click Security & Privacy then select the Privacy tab. Remove the existing Files and Folders permission for OpenEmu, if exists, and instead grant Full Disk Access.", comment: ""))
        }
        message = Reason.allCases.compactMap { reason in
            lines[reason].map { ([reason.title] + $0).joined(separator: "\n") }
        }.joined(separator: "\n\n")
    }
    
    func present() {
        guard let window = NSApp.windows.first(where: { $0.windowController is MainWindowController }) else { return }
        let alert = OEAlert()
        alert.messageText = NSLocalizedString("Files failed to import.", comment: "")
        alert.informativeText = message
        alert.defaultButtonTitle = NSLocalizedString("View Guide in Browser", comment: "")
        alert.alternateButtonTitle = NSLocalizedString("Dismiss", comment: "")
        alert.beginSheetModal(for: window) { result in
            if result == .alertFirstButtonReturn { NSWorkspace.shared.open(Self.guideURL) }
        }
    }
}
