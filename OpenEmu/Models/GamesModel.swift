import AppKit
import CoreData
import Observation
import SwiftUI

/// A game as the library lists it. The details are read when a row is drawn or sorted by, since most
/// rows of a large library never are.
struct GameRow: Identifiable, Equatable {
    
    enum Status {
        case playing, missing, unplayed
    }
    
    let id: NSManagedObjectID
    let game: OEDBGame
    let title: String
    let sortTitle: String
    /// Differs after every reload, so views read the details again.
    let revision: Int
    
    init(_ game: OEDBGame, revision: Int) {
        self.game = game
        self.revision = revision
        id = game.objectID
        title = game.displayName
        sortTitle = game.cleanDisplayName
    }
    
    static func == (a: GameRow, b: GameRow) -> Bool {
        a.id == b.id && a.revision == b.revision && a.title == b.title
    }
    
    /// A deleted game can still be on screen until the next reload.
    private var isAlive: Bool { game.managedObjectContext != nil && !game.isDeleted }
    
    var rating: Int { isAlive ? game.rating?.intValue ?? 0 : 0 }
    var systemName: String { isAlive ? game.system?.name ?? "" : "" }
    var lastPlayed: Date? { isAlive ? game.lastPlayed : nil }
    /// Games played on the same day are sorted by title.
    var lastPlayedDay: Date { lastPlayed.map(Calendar.current.startOfDay) ?? .distantPast }
    var saveStateCount: Int { isAlive ? game.saveStateCount : 0 }
    var playCount: Int { isAlive ? Int(game.playCount) : 0 }
    var playTime: TimeInterval { isAlive ? game.playTime : 0 }
    var isMissing: Bool { isAlive && game.status == .alert }
    
    func status(openGames: Set<NSManagedObjectID>) -> Status? {
        openGames.contains(id) ? .playing : isMissing ? .missing : lastPlayed == nil ? .unplayed : nil
    }
}

/// The games of the selected system or collection.
@Observable
final class GamesModel {
    
    enum ViewMode: Int {
        // The values the old library stored.
        case grid = 0, list = 2
    }
    
    static let viewModeKey = "lastCollectionView"
    
    private(set) var rows: [GameRow] = []
    /// The rows in the list's order.
    private(set) var sortedRows: [GameRow] = []
    private(set) var openGames: Set<NSManagedObjectID> = []
    /// Whether the system or collection has no games at all, whatever the search says.
    private(set) var isEmpty = true
    private(set) var showsSystem = true
    var editingID: NSManagedObjectID?
    var scrollTarget: NSManagedObjectID?
    
    var selection: Set<NSManagedObjectID> = [] {
        didSet {
            guard selection != oldValue else { return }
            savedSelection.save(selectedGames)
            selectionDidChange()
        }
    }
    
    var sortOrder: [KeyPathComparator<GameRow>] {
        didSet {
            GameListSort.save(sortOrder)
            sortRows()
        }
    }
    
    var searchTerm = "" {
        didSet { if searchTerm != oldValue { filterRows() } }
    }
    
    var viewMode: ViewMode {
        didSet { UserDefaults.standard.set(viewMode.rawValue, forKey: Self.viewModeKey) }
    }
    
    @ObservationIgnored let database: OELibraryDatabase
    @ObservationIgnored private(set) var collection: GameCollectionViewItemProtocol?
    @ObservationIgnored var selectionDidChange: () -> Void = {}
    @ObservationIgnored private var allRows: [GameRow] = []
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private let savedSelection = SavedSelection(key: "OESelectedGamesKey")
    
    init(database: OELibraryDatabase) {
        self.database = database
        viewMode = ViewMode(rawValue: UserDefaults.standard.integer(forKey: Self.viewModeKey)) ?? .grid
        sortOrder = GameListSort.load()
    }
    
    // MARK: - Content
    
    func show(_ collection: GameCollectionViewItemProtocol?) {
        self.collection = collection
        showsSystem = collection?.shouldShowSystemColumnInListView ?? true
        editingID = nil
        // Read first: the selection is saved again as it changes.
        let saved = savedSelection.load(in: database.mainThreadContext)
        reload()
        selection = saved.intersection(rows.map(\.id))
        scrollTarget = sortedRows.first { selection.contains($0.id) }?.id
    }
    
    func reload() {
        revision += 1
        var games: [OEDBGame] = []
        if let collection {
            let request = NSFetchRequest<OEDBGame>(entityName: OEDBGame.entityName)
            request.predicate = collection.fetchPredicate
            request.fetchLimit = max(0, collection.fetchLimit)
            request.sortDescriptors = collection.fetchSortDescriptors
            request.relationshipKeyPathsForPrefetching = ["boxImage", "system"]
            do {
                games = try database.mainThreadContext.fetch(request)
            } catch {
                NSLog("Error while fetching games: %@", error.localizedDescription)
            }
        }
        openGames = Set(NSDocumentController.shared.documents.compactMap { ($0 as? OEGameDocument)?.rom?.game?.objectID })
        allRows = games.map { GameRow($0, revision: revision) }
            .sorted { $0.sortTitle.caseInsensitiveCompare($1.sortTitle) == .orderedAscending }
        isEmpty = allRows.isEmpty
        filterRows()
    }
    
    private func filterRows() {
        let words = searchTerm.split(separator: " ")
        rows = words.isEmpty ? allRows : allRows.filter { row in
            words.allSatisfy { row.title.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
        sortRows()
        let visible = selection.intersection(rows.map(\.id))
        if visible != selection { selection = visible }
    }
    
    private func sortRows() {
        sortedRows = rows.sorted(using: sortOrder + [KeyPathComparator(\.sortTitle, comparator: .localizedStandard)])
    }
    
    func row(_ id: NSManagedObjectID) -> GameRow? {
        rowsByID[id]
    }
    
    @ObservationIgnored private var cachedIndex: (revision: Int, rows: [NSManagedObjectID: GameRow]) = (-1, [:])
    private var rowsByID: [NSManagedObjectID: GameRow] {
        if cachedIndex.revision != revision {
            cachedIndex = (revision, Dictionary(allRows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }))
        }
        return cachedIndex.rows
    }
    
    /// The selected games, in the order they are shown.
    var selectedGames: [OEDBGame] { games(selection) }
    
    func games(_ ids: Set<NSManagedObjectID>) -> [OEDBGame] {
        guard !ids.isEmpty else { return [] }
        return (viewMode == .list ? sortedRows : rows).filter { ids.contains($0.id) }.map(\.game)
    }
    
    // MARK: - Changes
    
    func rename(_ id: NSManagedObjectID, to title: String) {
        guard let game = row(id)?.game, !title.isEmpty else { return }
        game.displayName = title
        game.save()
        reload()
    }
    
    func rate(_ games: [OEDBGame], _ rating: Int) {
        games.forEach { $0.rating = rating as NSNumber }
        games.last?.save()
        reload()
    }
}

/// Stores the list's sort order, and reads the one older versions stored.
enum GameListSort {
    
    private static let key = "GameListSortOrder"
    private static let legacyKey = "OEGameTableSortDescriptors"
    
    /// Column names are those of the old table, so its saved order can be read.
    private static let columns: [(name: String, comparator: KeyPathComparator<GameRow>)] = [
        ("listViewTitle", KeyPathComparator(\.title, comparator: .localizedStandard)),
        ("listViewRating", KeyPathComparator(\.rating)),
        ("listViewLastPlayed", KeyPathComparator(\.lastPlayedDay)),
        ("lastPlayed", KeyPathComparator(\.lastPlayedDay)),
        ("listViewConsoleName", KeyPathComparator(\.systemName, comparator: .localizedStandard)),
        ("listViewSaveStateCount", KeyPathComparator(\.saveStateCount)),
        ("listViewPlayCount", KeyPathComparator(\.playCount)),
        ("listViewPlayTime", KeyPathComparator(\.playTime)),
    ]
    
    static func save(_ order: [KeyPathComparator<GameRow>], to defaults: UserDefaults = .standard) {
        guard let first = order.first, let column = columns.first(where: { $0.comparator.keyPath == first.keyPath }) else { return }
        defaults.set([column.name, first.order == .forward ? "ascending" : "descending"], forKey: key)
    }
    
    static func load(from defaults: UserDefaults = .standard) -> [KeyPathComparator<GameRow>] {
        var saved = defaults.stringArray(forKey: key)
        if saved == nil, let data = defaults.data(forKey: legacyKey),
           let old = try? NSKeyedUnarchiver.unarchivedArrayOfObjects(ofClass: NSSortDescriptor.self, from: data)?.first, let name = old.key {
            saved = [name, old.ascending ? "ascending" : "descending"]
        }
        var comparator = columns.first { $0.name == saved?.first }?.comparator ?? columns[0].comparator
        comparator.order = saved?.last == "descending" ? .reverse : .forward
        return [comparator]
    }
}
