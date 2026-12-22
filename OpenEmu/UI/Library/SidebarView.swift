import OpenEmuKit
import SwiftUI

struct SidebarView: View {
    
    @Bindable var model: SidebarModel
    @Bindable var importer: ImportModel
    /// The group whose Edit button shows the list of consoles.
    @State private var systemsPopover: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    
    var body: some View {
        List(selection: $model.selection) {
            ForEach(model.systemGroups) { group in
                Section {
                    ForEach(group.rows) { row in
                        SidebarRow(row: row, model: model)
                            .contextMenu { MenuEntries(entries: menu(for: row)) }
                            .onDrop(of: [.fileURL], delegate: FileImportDrop(importFiles: model.importFiles))
                    }
                } header: {
                    SidebarHeader(title: group.title, isActive: systemsPopover == group.id) {
                        Button(NSLocalizedString("Edit", tableName: "OEControls", comment: "")) { systemsPopover = group.id }
                            .popover(isPresented: Binding(get: { systemsPopover == group.id }, set: { if !$0 { systemsPopover = nil } }), arrowEdge: .trailing) {
                                AvailableSystemsList().padding(8).frame(width: 220, height: 500)
                            }
                    }
                    .onDrop(of: [.fileURL], delegate: FileImportDrop(importFiles: model.importFiles))
                }
            }
            Section {
                ForEach(model.collections) { row in
                    SidebarRow(row: row, model: model)
                        .contextMenu { MenuEntries(entries: menu(for: row)) }
                        .collectionDrop(model: model, row: row.collection == nil ? nil : row)
                }
            } header: {
                SidebarHeader(title: NSLocalizedString("Collections", comment: ""), isActive: false) {
                    Button { newCollection() } label: { Image(systemName: "plus.circle") }
                        .help(NSLocalizedString("New Collection", comment: ""))
                        .accessibilityLabel(NSLocalizedString("New Collection", comment: ""))
                }
                .collectionDrop(model: model, row: nil)
            }
        }
        .listStyle(.sidebar)
        .onDeleteCommand { selectedCollection.map(model.remove) }
        .onKeyPress(.return) {
            guard model.editingID == nil, let row = selectedCollection else { return .ignored }
            model.editingID = row.id
            return .handled
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if importer.isVisible {
                ImportPanel(model: importer).transition(.move(edge: .bottom))
            }
        }
        .animation(reduceMotion ? nil : .default, value: importer.isVisible)
        .sheet(isPresented: $importer.isShowingIssues) { ImportIssuesSheet(model: importer) }
        .onReceive(NotificationCenter.default.publisher(for: .chooseSystems)) { _ in systemsPopover = model.systemGroups.first?.id }
    }
    
    private var selectedCollection: SidebarModel.Row? {
        model.collections.first { $0.id == model.selection && $0.isEditable }
    }
    
    private func newCollection() {
        _ = model.addCollection()
    }
    
    // MARK: - Context Menu
    
    private func menu(for row: SidebarModel.Row) -> [MenuEntry] {
        if let system = row.item as? OEDBSystem { return menu(for: system) }
        let new = MenuEntry.item(NSLocalizedString("New Collection", comment: ""), action: newCollection)
        guard row.isEditable, let collection = row.item as? OEDBCollection else { return [new] }
        return [
            .item(.localizedStringWithFormat(NSLocalizedString("Rename \"%@\"", comment: "Rename collection sidebar context menu item"), row.name)) {
                model.selection = row.id
                model.editingID = row.id
            },
            .item(NSLocalizedString("Duplicate Collection", comment: "")) { model.duplicate(collection) },
            .item(NSLocalizedString("Delete Collection", comment: ""), isDestructive: true) { model.remove(row) },
            .separator,
            new,
        ]
    }
    
    private func menu(for system: OEDBSystem) -> [MenuEntry] {
        let identifier = system.systemIdentifier
        var menu = [MenuEntry.item(NSLocalizedString("Edit Game Controls…", comment: "")) {
            NotificationCenter.default.post(name: PreferencesWindowController.openPaneNotificationName, object: nil, userInfo: [
                PreferencesWindowController.userInfoPanelNameKey: "Controls",
                PreferencesWindowController.userInfoSystemIdentifierKey: identifier,
            ])
        }]
        let cores = OECorePlugin.corePlugins(forSystemIdentifier: identifier)
        if cores.count > 1 {
            let key = "defaultCore.\(identifier)"
            let current = UserDefaults.standard.string(forKey: key)
            menu.append(.submenu(NSLocalizedString("Default Core", comment: "Sidebar context menu item to pick default core for a system"), cores.map { core in
                .item(core.displayName, state: core.bundleIdentifier == current ? .on : .off) {
                    UserDefaults.standard.set(core.bundleIdentifier, forKey: key)
                }
            }))
        }
        menu.append(.item(.localizedStringWithFormat(NSLocalizedString("Hide \"%@\"", comment: ""), system.name)) {
            _ = system.toggleEnabledAndPresentError()
        })
        return menu
    }
}

extension Notification.Name {
    /// Opens the sidebar's list of consoles to show.
    static let chooseSystems = Notification.Name("OEChooseSystems")
}

private struct SidebarRow: View {
    
    let row: SidebarModel.Row
    let model: SidebarModel
    
    var body: some View {
        Group {
            if model.editingID == row.id {
                RenameField(title: row.name) { model.rename(row, to: $0) } end: { model.editingID = nil }
            } else {
                Text(verbatim: row.name).lineLimit(1)
            }
        }
        .tag(row.id)
    }
}

/// A section title whose button shows while the pointer is over it.
private struct SidebarHeader<Accessory: View>: View {
    
    let title: String
    let isActive: Bool
    @ViewBuilder let accessory: Accessory
    @State private var isHovering = false
    
    var body: some View {
        HStack {
            Text(verbatim: title)
            Spacer()
            accessory
                .buttonStyle(.borderless)
                .controlSize(.small)
                .opacity(isHovering || isActive ? 1 : 0)
        }
        .contentShape(.rect)
        .onHover { isHovering = $0 }
    }
}

/// Accepts library games and files, for a collection or to make a new one.
private struct CollectionDrop: DropDelegate {
    
    let model: SidebarModel
    let row: SidebarModel.Row?
    @Binding var isTargeted: Bool
    
    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: [.libraryGame, .fileURL]) }
    func dropEntered(info: DropInfo) { isTargeted = true }
    func dropExited(info: DropInfo) { isTargeted = false }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .copy) }
    
    func performDrop(info: DropInfo) -> Bool {
        isTargeted = false
        let games = info.itemProviders(for: [.libraryGame])
        let files = info.itemProviders(for: [.fileURL])
        Task { @MainActor in
            if games.isEmpty {
                model.importFiles(await files.fileURLs(), to: row)
            } else {
                model.addGames(await games.gameURIs(), to: row)
            }
        }
        return true
    }
}

private struct CollectionDropModifier: ViewModifier {
    
    let model: SidebarModel
    let row: SidebarModel.Row?
    @State private var isTargeted = false
    
    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            .background {
                if isTargeted {
                    RoundedRectangle(cornerRadius: 5).strokeBorder(.tint, lineWidth: 2).padding(-3)
                }
            }
            .onDrop(of: [.libraryGame, .fileURL], delegate: CollectionDrop(model: model, row: row, isTargeted: $isTargeted))
    }
}

private extension View {
    func collectionDrop(model: SidebarModel, row: SidebarModel.Row?) -> some View {
        modifier(CollectionDropModifier(model: model, row: row))
    }
}
