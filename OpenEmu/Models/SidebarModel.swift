import AppKit
import OpenEmuKit

/// The consoles and collections in the library's sidebar.
@Observable
final class SidebarModel {
    
    struct Row: Identifiable {
        
        let id: String
        let name: String
        let isEditable: Bool
        let item: SidebarItem
        
        init?(_ item: SidebarItem) {
            guard let id = item.sidebarID else { return nil }
            self.id = id
            self.item = item
            name = item.sidebarName
            isEditable = item.isEditableInSidebar
        }
        
        /// A collection games can be added to by hand.
        var collection: OEDBCollection? {
            guard let collection = item as? OEDBCollection, type(of: collection) == OEDBCollection.self else { return nil }
            return collection
        }
    }
    
    private static let selectionKey = "lastSidebarSelection"
    
    struct SystemGroup: Identifiable {
        let id: String
        let title: String
        let rows: [Row]
    }
    
    /// The consoles by manufacturer, oldest first.
    private(set) var systemGroups: [SystemGroup] = []
    private(set) var collections: [Row] = []
    var editingID: String?
    
    var selection: String? {
        didSet {
            guard selection != oldValue else { return }
            if let selection { UserDefaults.standard.set(selection, forKey: Self.selectionKey) }
            selectionDidChange()
        }
    }
    
    @ObservationIgnored var selectionDidChange: () -> Void = {}
    @ObservationIgnored private let database: OELibraryDatabase
    @ObservationIgnored private let tokens = NotificationTokens()
    
    init(database: OELibraryDatabase) {
        self.database = database
        reload()
        let saved = UserDefaults.standard.string(forKey: Self.selectionKey)
        selection = rows.first { $0.id == saved }?.id ?? rows.first?.id
        tokens.observe(.OEDBSystemAvailabilityDidChange) { [weak self] _ in self?.reload() }
        tokens.observe(.libraryLocationDidChange) { [weak self] _ in self?.reload() }
    }
    
    private var rows: [Row] { systemGroups.flatMap(\.rows) + collections }
    var selectedItem: SidebarItem? { rows.first { $0.id == selection }?.item }
    
    func reload() {
        let previousRows = rows
        let systems = OEDBSystem.enabledSystems(in: database.mainThreadContext).compactMap(Row.init)
        systemGroups = SystemInfo.group(systems, identifier: \.id, name: \.name).map { manufacturer, rows in
            SystemGroup(id: manufacturer ?? "", title: manufacturer ?? NSLocalizedString("Other", comment: "Sidebar heading for consoles by other manufacturers"), rows: rows)
        }
        collections = database.collections.compactMap(Row.init)
        
        // If the selected row is gone, select the nearest one that is left, looking up first.
        guard let selection, !rows.contains(where: { $0.id == selection }) else { return }
        let index = previousRows.firstIndex { $0.id == selection } ?? 0
        let remaining = Set(rows.map(\.id))
        let neighbours = previousRows[..<index].reversed() + previousRows[index...]
        self.selection = neighbours.first { remaining.contains($0.id) }?.id ?? rows.first?.id
    }
    
    // MARK: - Collections
    
    func addCollection(with games: [OEDBGame] = [], name: String? = nil, startEditing: Bool = true) -> OEDBCollection {
        let collection = database.addNewCollection(name ?? (games.count == 1 ? games[0].displayName : nil))
        if !games.isEmpty { collection.games = Set(games) }
        collection.save()
        reload()
        selection = collection.sidebarID
        if startEditing { editingID = collection.sidebarID }
        return collection
    }
    
    func rename(_ row: Row, to name: String) {
        guard let collection = row.item as? OEDBCollection else { return }
        collection.name = name
        collection.save()
        reload()
    }
    
    func duplicate(_ collection: OEDBCollection) {
        let format = NSLocalizedString("%@ copy", comment: "Duplicated collection name")
        let copy = database.addNewCollection(String.localizedStringWithFormat(format, collection.name))
        copy.games = collection.games
        copy.save()
        reload()
    }
    
    func remove(_ row: Row) {
        guard row.isEditable, let collection = row.item as? OEDBCollection,
              OEAlert.removeCollection(name: row.name).runModal() == .alertFirstButtonReturn else { return }
        collection.delete()
        collection.save()
        reload()
    }
    
    // MARK: - Drops
    
    /// - Parameter row: The collection dropped on, or nil to make a new one.
    func addGames(_ uris: [URL], to row: Row?) {
        let games = uris.compactMap { OEDBGame.object(withURI: $0, in: database.mainThreadContext) }
        guard !games.isEmpty else { return }
        if let collection = row?.collection {
            collection.games.formUnion(games)
            collection.save()
        } else {
            _ = addCollection(with: games, startEditing: false)
        }
    }
    
    func importFiles(_ urls: [URL], to row: Row?) {
        guard !urls.isEmpty else { return }
        let name = urls.count == 1 ? urls[0].deletingPathExtension().lastPathComponent : nil
        let collection = row?.collection ?? addCollection(name: name, startEditing: false)
        database.importer.importItems(at: urls, intoCollectionWith: collection.permanentID)
    }
    
    /// Imports files into the library without adding them to a collection.
    func importFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        database.importer.importItems(at: urls)
    }
}
