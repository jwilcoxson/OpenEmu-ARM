import SwiftUI
import OpenEmuKit

/// Switches systems on and off. Used in Settings and in the sidebar's Edit popover.
struct AvailableSystemsList: View {
    
    @State private var model = AvailableSystemsModel()
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(model.systems) { system in
                    HStack {
                        Toggle(system.name, isOn: Binding(get: { system.isEnabled }, set: { _ in model.toggle(system) }))
                            .toggleStyle(.checkbox)
                            .disabled(!system.hasPlugin)
                        if let warning = system.warning {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.yellow)
                                .help(warning)
                                .accessibilityLabel(warning)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(4)
        }
        .scrollDisabled(false)
    }
}

@Observable
final class AvailableSystemsModel {
    
    struct System: Identifiable {
        let id: String
        let name: String
        let isEnabled: Bool
        let hasPlugin: Bool
        let warning: String?
    }
    
    private(set) var systems: [System] = []
    @ObservationIgnored private let tokens = NotificationTokens()
    @ObservationIgnored private var plugins: KeyValueObserver?
    
    init() {
        reload()
        tokens.observe(.OEDBSystemAvailabilityDidChange) { [weak self] _ in self?.reload() }
        plugins = KeyValueObserver(OESystemPlugin.self, keyPath: "allPlugins") { [weak self] in self?.reload() }
    }
    
    private func reload() {
        guard let context = OELibraryDatabase.default?.mainThreadContext else { return }
        let supported = Set(OECorePlugin.allPlugins.flatMap(\.systemIdentifiers))
        systems = OEDBSystem.allSystems(in: context).map { system in
            var warnings: [String] = []
            if system.plugin == nil {
                warnings.append(NSLocalizedString("The System plugin could not be found!", comment: ""))
            }
            if !supported.contains(system.systemIdentifier) {
                warnings.append(NSLocalizedString("This System has no corresponding core installed.", comment: ""))
            }
            return System(id: system.systemIdentifier, name: system.name, isEnabled: system.isEnabled,
                          hasPlugin: system.plugin != nil, warning: warnings.isEmpty ? nil : warnings.joined(separator: "\n"))
        }
    }
    
    func toggle(_ system: System) {
        guard let context = OELibraryDatabase.default?.mainThreadContext else { return }
        OEDBSystem.system(for: system.id, in: context)?.toggleEnabledAndPresentError()
        reload()
    }
}
