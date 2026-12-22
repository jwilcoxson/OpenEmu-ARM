import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// A reference to a game in the library, dragged onto a collection.
    static let libraryGame = UTType(exportedAs: "org.openemu.game")
}

/// The library's list view.
struct GamesTable: View {
    
    private static let columnsKey = "GameListColumns"
    
    @Bindable var model: GamesModel
    let menu: (Set<NSManagedObjectID>) -> [MenuEntry]
    let open: (OEDBGame) -> Void
    let delete: () -> Void
    let importFiles: ([URL]) -> Void
    @State private var columns = Self.savedColumns()
    
    var body: some View {
        ScrollViewReader { proxy in
            Table(of: GameRow.self, selection: $model.selection, sortOrder: $model.sortOrder, columnCustomization: $columns) {
                statusColumns
                playColumns
            } rows: {
                ForEach(model.sortedRows) { row in
                    TableRow(row).itemProvider { Self.itemProvider(row.game) }
                }
            }
            .onChange(of: model.scrollTarget, initial: true) {
                if let id = model.scrollTarget { proxy.scrollTo(id) }
            }
        }
        .contextMenu(forSelectionType: NSManagedObjectID.self) { ids in
            MenuEntries(entries: ids.isEmpty ? [] : menu(ids))
        } primaryAction: { ids in
            if ids.count == 1, let game = model.games(ids).first { open(game) }
        }
        .onDeleteCommand(perform: delete)
        .onDrop(of: [.fileURL], delegate: FileImportDrop(importFiles: importFiles))
        .onChange(of: columns) { Self.save(columns) }
    }
    
    @TableColumnBuilder<GameRow, KeyPathComparator<GameRow>>
    private var statusColumns: some TableColumnContent<GameRow, KeyPathComparator<GameRow>> {
        TableColumn("") { row in
            GameStatusIcon(status: row.status(openGames: model.openGames))
        }
        .width(17)
        .customizationID("listViewStatus")
        .disabledCustomizationBehavior(.all)
        
        TableColumn(NSLocalizedString("Name", comment: "Game table, column header"), sortUsing: KeyPathComparator(\GameRow.title, comparator: .localizedStandard)) { row in
            if model.editingID == row.id {
                RenameField(title: row.title) { model.rename(row.id, to: $0) } end: { model.editingID = nil }
            } else {
                Text(verbatim: row.title).help(row.title)
            }
        }
        .width(min: 100, ideal: 334)
        .customizationID("listViewTitle")
        .disabledCustomizationBehavior(.visibility)
        
        TableColumn(NSLocalizedString("Rating", comment: "Game table, column header"), sortUsing: KeyPathComparator(\GameRow.rating)) { row in
            RatingView(rating: row.rating) { model.rate([row.game], $0) }
        }
        .width(min: 66, ideal: 70, max: 90)
        .customizationID("listViewRating")
        
        TableColumn(NSLocalizedString("Last Played", comment: "Game table, column header"), sortUsing: KeyPathComparator(\GameRow.lastPlayedDay)) { row in
            if let date = row.lastPlayed {
                Text(date, format: .dateTime.year().month().day())
            }
        }
        .width(min: 90, ideal: 103)
        .customizationID("listViewLastPlayed")
    }
    
    @TableColumnBuilder<GameRow, KeyPathComparator<GameRow>>
    private var playColumns: some TableColumnContent<GameRow, KeyPathComparator<GameRow>> {
        if model.showsSystem {
            TableColumn(NSLocalizedString("System", comment: "Game table, column header"), sortUsing: KeyPathComparator(\GameRow.systemName, comparator: .localizedStandard)) { row in
                Text(verbatim: row.systemName)
            }
            .width(min: 90, ideal: 104)
            .customizationID("listViewConsoleName")
        }
        
        TableColumn(NSLocalizedString("Save States", comment: "Game table, column header"), sortUsing: KeyPathComparator(\GameRow.saveStateCount)) { row in
            Text(verbatim: row.saveStateCount > 0 ? row.saveStateCount.formatted() : "").monospacedDigit()
        }
        .width(min: 70, ideal: 90)
        .alignment(.trailing)
        .customizationID("listViewSaveStateCount")
        
        TableColumn(NSLocalizedString("Play Count", comment: "Game table, column header"), sortUsing: KeyPathComparator(\GameRow.playCount)) { row in
            Text(verbatim: row.playCount > 0 ? row.playCount.formatted() : "").monospacedDigit()
        }
        .width(min: 70, ideal: 90)
        .alignment(.trailing)
        .customizationID("listViewPlayCount")
        
        TableColumn(NSLocalizedString("Play Time", comment: "Game table, column header"), sortUsing: KeyPathComparator(\GameRow.playTime)) { row in
            Text(verbatim: row.playTime > 0 ? Duration.seconds(row.playTime).formatted(.units(allowed: [.days, .hours, .minutes, .seconds], width: .narrow)) : "")
                .monospacedDigit()
        }
        .width(min: 70, ideal: 90)
        .alignment(.trailing)
        .customizationID("listViewPlayTime")
    }
    
    // MARK: - Dragging
    
    private static func itemProvider(_ game: OEDBGame) -> NSItemProvider {
        let provider = game.defaultROM?.url.map { NSItemProvider(object: $0 as NSURL) } ?? NSItemProvider()
        let reference = Data(game.permanentIDURI.absoluteString.utf8)
        provider.registerDataRepresentation(forTypeIdentifier: UTType.libraryGame.identifier, visibility: .ownProcess) {
            $0(reference, nil)
            return nil
        }
        return provider
    }
    
    // MARK: - Column State
    
    private static func savedColumns() -> TableColumnCustomization<GameRow> {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: columnsKey), let saved = try? JSONDecoder().decode(TableColumnCustomization<GameRow>.self, from: data) {
            return saved
        }
        // Older versions stored whether each column was hidden.
        var columns = TableColumnCustomization<GameRow>()
        for (id, isHidden) in defaults.dictionary(forKey: "OEGameTableColumnsHiddenState") as? [String: Bool] ?? [:] where isHidden {
            columns[visibility: id] = .hidden
        }
        return columns
    }
    
    private static func save(_ columns: TableColumnCustomization<GameRow>) {
        UserDefaults.standard.set(try? JSONEncoder().encode(columns), forKey: columnsKey)
    }
}

private struct GameStatusIcon: View {
    
    let status: GameRow.Status?
    
    var body: some View {
        if let status {
            let (name, label) = switch status {
            case .playing: ("play.circle.fill", "Playing")
            case .missing: ("exclamationmark.triangle.fill", "Missing")
            case .unplayed: ("circle.fill", "Unplayed")
            }
            Image(systemName: name)
                .imageScale(.small)
                .foregroundStyle(status == .missing ? AnyShapeStyle(.orange) : AnyShapeStyle(.tint))
                .accessibilityLabel(Text(verbatim: label))
        }
    }
}

/// Imports files dropped from other apps, but not games dragged within the library.
struct FileImportDrop: DropDelegate {
    
    let importFiles: ([URL]) -> Void
    
    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: [.fileURL]) && !info.hasItemsConforming(to: [.libraryGame])
    }
    
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .copy) }
    
    func performDrop(info: DropInfo) -> Bool {
        let providers = info.itemProviders(for: [.fileURL])
        Task { @MainActor in importFiles(await providers.fileURLs()) }
        return true
    }
}

extension [NSItemProvider] {
    
    func fileURLs() async -> [URL] {
        var urls: [URL] = []
        for provider in self {
            if let data = await provider.data(for: .fileURL), let url = URL(dataRepresentation: data, relativeTo: nil) {
                urls.append(url.standardizedFileURL)
            }
        }
        return urls
    }
    
    /// The library games in a drag, as managed object URIs.
    func gameURIs() async -> [URL] {
        var uris: [URL] = []
        for provider in self {
            if let data = await provider.data(for: .libraryGame), let uri = URL(string: String(decoding: data, as: UTF8.self)) {
                uris.append(uri)
            }
        }
        return uris
    }
}

private extension NSItemProvider {
    func data(for type: UTType) async -> Data? {
        await withCheckedContinuation { continuation in
            _ = loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in continuation.resume(returning: data) }
        }
    }
}
