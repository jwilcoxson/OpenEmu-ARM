import SwiftUI
import OpenEmuKit

struct SystemFilesSettingsView: View {
    
    @State private var model = SystemFilesModel()
    @State private var isTargeted = false
    
    var body: some View {
        Form {
            Section {
                Text(introduction).font(.callout)
            }
            ForEach(model.cores) { core in
                Section(core.name) {
                    ForEach(core.files) { file in
                        SystemFileRow(file: file)
                            .contextMenu {
                                Button(NSLocalizedString("Delete", comment: ""), role: .destructive) { model.delete(file) }
                                    .disabled(!file.isAvailable)
                            }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 540, height: 460)
        .overlay {
            if isTargeted {
                RoundedRectangle(cornerRadius: 8).strokeBorder(.tint, lineWidth: 2)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            model.importFiles(urls)
        } isTargeted: { isTargeted = $0 }
    }
    
    private var introduction: AttributedString {
        let link = NSLocalizedString("User guide on BIOS files", comment: "Bios files introduction text, active region")
        let format = NSLocalizedString("In order to emulate some systems, BIOS files are needed due to increasing complexity of the hardware and software of modern gaming consoles. Please read our %@ for more information.", comment: "BIOS files preferences introduction text")
        var text = AttributedString(String(format: format, link))
        if let range = text.range(of: link) {
            text[range].link = .userGuideBIOSFiles
        }
        return text
    }
}

private struct SystemFileRow: View {
    
    let file: SystemFilesModel.File
    
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: file.description)
                Text(verbatim: "\(file.name) (\(file.size))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .help("MD5: \(file.hashes)")
            }
            Spacer()
            Image(file.isAvailable ? "bios_found" : "bios_missing")
                .renderingMode(.template)
                .foregroundStyle(file.isAvailable ? .green : .orange)
                .accessibilityLabel(file.isAvailable ? Text("Found") : Text("Missing"))
        }
    }
}

@Observable
final class SystemFilesModel {
    
    struct File: Identifiable {
        let id: String
        let name: String
        let description: String
        let size: String
        let hashes: String
        let isAvailable: Bool
    }
    
    struct Core: Identifiable {
        let id: String
        let name: String
        let files: [File]
    }
    
    private(set) var cores: [Core] = []
    @ObservationIgnored private let tokens = NotificationTokens()
    @ObservationIgnored private var plugins: KeyValueObserver?
    
    init() {
        reload()
        tokens.observe(.didImportBIOSFile) { [weak self] _ in self?.reload() }
        plugins = KeyValueObserver(OECorePlugin.self, keyPath: "allPlugins") { [weak self] in self?.reload() }
    }
    
    private func reload() {
        cores = OECorePlugin.allPlugins.compactMap { core in
            let files = core.requiredFiles.enumerated().map { index, info in
                let name = info["Name"] as? String ?? ""
                let size = (info["Size"] as? NSNumber)?.int64Value ?? 0
                return File(id: "\(core.bundleIdentifier)/\(index)/\(name)", name: name,
                            description: info["Description"] as? String ?? "",
                            size: ByteCountFormatter.string(fromByteCount: size, countStyle: .file),
                            hashes: BIOSFile.hashes(for: info).joined(separator: ", "),
                            isAvailable: BIOSFile.isBIOSFileAvailable(withFileInfo: info))
            }
            guard !files.isEmpty else { return nil }
            return Core(id: core.bundleIdentifier, name: core.displayName, files: files.sorted { $0.description < $1.description })
        }
    }
    
    func delete(_ file: File) {
        BIOSFile.deleteBIOSFile(withFileName: file.name)
        reload()
    }
    
    /// Imports every BIOS file among the URLs, looking inside folders. Returns whether there were any.
    func importFiles(_ urls: [URL]) -> Bool {
        let files = urls.flatMap { url -> [URL] in
            guard url.isDirectory else { return [url] }
            let contents = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey], options: [.skipsHiddenFiles, .skipsPackageDescendants])
            return contents?.compactMap { $0 as? URL }.filter { !$0.isDirectory } ?? []
        }
        return files.reduce(false) { BIOSFile.checkIfBIOSFileAndImport(at: $1) || $0 }
    }
}
