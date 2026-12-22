import SwiftUI

struct CoresSettingsView: View {
    
    @State private var model = CoresModel()
    
    var body: some View {
        Table(model.cores) {
            TableColumn(NSLocalizedString("Core", comment: "Cores preferences, column header")) { core in
                Text(verbatim: core.name).bold()
            }
            .width(130)
            TableColumn(NSLocalizedString("System", comment: "Cores preferences, column header")) { core in
                Text(verbatim: core.systems).help(core.systems)
            }
            TableColumn(NSLocalizedString("Version", comment: "Cores preferences, column header")) { core in
                if core.isDownloading {
                    ProgressView().controlSize(.small)
                } else if core.hasUpdate {
                    Button(NSLocalizedString("Update", comment: "Update Core")) { model.update(core) }
                        .controlSize(.small)
                } else {
                    Text(verbatim: core.version)
                }
            }
            .width(80)
        }
        .frame(width: 540, height: 460)
        .onAppear(perform: CoreUpdater.shared.checkForUpdates)
    }
}

@Observable
final class CoresModel {
    
    struct Core: Identifiable {
        let id: String
        let name: String
        let systems: String
        let version: String
        let isDownloading: Bool
        let hasUpdate: Bool
    }
    
    private(set) var cores: [Core] = []
    @ObservationIgnored private var observation: NSKeyValueObservation?
    
    init() {
        observation = CoreUpdater.shared.observe(\.coreList, options: .initial) { [weak self] updater, _ in
            self?.cores = updater.coreList.map {
                Core(id: $0.bundleIdentifier, name: $0.name, systems: $0.systemNames.joined(separator: ", "),
                     version: $0.version, isDownloading: $0.isDownloading, hasUpdate: $0.hasUpdate)
            }
        }
    }
    
    func update(_ core: Core) {
        guard let download = CoreUpdater.shared.coreList.first(where: { $0.bundleIdentifier == core.id }) else { return }
        CoreUpdater.shared.installCoreInBackgroundUserInitiated(download)
    }
}
