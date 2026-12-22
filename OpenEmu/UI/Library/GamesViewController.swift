import SwiftUI

/// The games of one system or collection, as a grid or a list.
final class GamesViewController: LibraryPaneController, NSMenuItemValidation {
    
    let model: GamesModel
    private lazy var gridController = GridController(source: self)
    private lazy var listController = NSHostingController(rootView: GamesTable(
        model: model,
        menu: { [unowned self] in menu(for: model.games($0)) },
        open: { [unowned self] in open($0) },
        delete: { [unowned self] in delete(nil) },
        importFiles: { [unowned self] in importFiles($0) }))
    private var titleObservation: NSKeyValueObservation?
    private var isSyncingSelection = false
    
    override init(database: OELibraryDatabase) {
        model = GamesModel(database: database)
        super.init(database: database)
    }
    
    override var grid: GridController? { gridController }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        addChild(gridController)
        listController.sizingOptions = []
        addChild(listController)
        model.selectionDidChange = { [weak self] in
            guard let self, !isSyncingSelection, model.viewMode == .grid else { return }
            gridController.select(model.selection, scroll: false)
        }
        tokens.observe(.gameDocumentsDidChange) { [weak self] _ in self?.reloadSoon() }
        titleObservation = UserDefaults.standard.observe(\.displayGameTitle) { [weak self] _, _ in
            DispatchQueue.main.async { self?.reload() }
        }
    }
    
    override func viewDidAppear() {
        super.viewDidAppear()
        gridController.setZoom(CGFloat(UserDefaults.standard.float(forKey: Self.gridSizeKey)))
        update()
        scrollToSelection()
    }
    
    override func viewDidDisappear() {
        super.viewDidDisappear()
        // Keep the search when the view makes way for a game.
        if NSDocumentController.shared.currentDocument == nil {
            model.searchTerm = ""
        }
    }
    
    // MARK: - Content
    
    func show(_ collection: GameCollectionViewItemProtocol?) {
        loadViewIfNeeded()
        blankSlate.representedObject = collection
        model.show(collection)
        update()
        scrollToSelection()
    }
    
    override func reload() {
        super.reload()
        model.reload()
        update()
    }
    
    private func update() {
        if model.viewMode == .grid {
            isSyncingSelection = true
            gridController.show([GridSection(items: model.rows.map(\.id))])
            gridController.select(model.selection, scroll: false)
            isSyncingSelection = false
        }
        display(model.isEmpty ? blankSlate : model.viewMode == .grid ? gridController.view : listController.view)
        
        guard view.window != nil, let toolbar else { return }
        let isGrid = model.viewMode == .grid
        toolbar.update(viewMode: isGrid ? 0 : 1, canChangeViewMode: !model.isEmpty, canResizeGrid: isGrid && !model.isEmpty, canSearch: !model.isEmpty)
        toolbar.searchField.searchMenuTemplate = nil
        if toolbar.searchField.stringValue != model.searchTerm { toolbar.searchField.stringValue = model.searchTerm }
        toolbar.addButton.isEnabled = true
    }
    
    private func scrollToSelection() {
        guard !model.isEmpty, !model.selection.isEmpty else { return }
        if model.viewMode == .grid {
            gridController.select(model.selection, scroll: true)
        } else {
            model.scrollTarget = model.selectedGames.first?.objectID
        }
    }
    
    func setViewMode(_ mode: GamesModel.ViewMode) {
        model.viewMode = mode
        update()
        scrollToSelection()
    }
    
    func search(_ text: String) {
        model.searchTerm = text
        update()
    }
    
    override var importCollection: OEDBCollection? {
        // Smart collections pick their own games.
        guard let collection = model.collection as? OEDBCollection, type(of: collection) == OEDBCollection.self else { return nil }
        return collection
    }
    
    var selectedGames: [OEDBGame] { model.selectedGames }
    
    // MARK: - Actions
    
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(showInFinder(_:)), #selector(delete(_:)): !model.selection.isEmpty
        default: true
        }
    }
    
    private func open(_ game: OEDBGame) {
        NSApp.sendAction(#selector(LibraryController.start(game:)), to: nil, from: game)
    }
    
    @IBAction func showInFinder(_ sender: Any?) { reveal(selectedGames) }
    @IBAction override func delete(_ sender: Any?) { remove(selectedGames) }
    
    private func reveal(_ games: [OEDBGame]) {
        NSWorkspace.shared.activateFileViewerSelecting(games.compactMap { $0.defaultROM?.url?.absoluteURL })
    }
    
    private func remove(_ games: [OEDBGame]) {
        guard !games.isEmpty else { return }
        if let collection = importCollection {
            guard OEAlert.removeGamesFromCollection(multipleGames: games.count > 1).runModal() == .alertFirstButtonReturn else { return }
            collection.games.subtract(games)
            collection.save()
        } else {
            guard OEAlert.removeGamesFromLibrary(multipleGames: games.count > 1).runModal() == .alertFirstButtonReturn else { return }
            // Only files inside the library folder go to the Trash.
            let romsFolder = database.romsFolderURL
            let movesFiles = games.contains { game in
                game.roms.contains { $0.url.map { url in romsFolder.map(url.isSubpath(of:)) ?? false } ?? false }
            }
            games.forEach { $0.delete(moveToTrash: movesFiles, keepSaveStates: false) }
            try? database.mainThreadContext.save()
        }
        reload()
    }
    
    private func add(_ games: [OEDBGame], to collection: OEDBCollection) {
        collection.games.formUnion(games)
        collection.save()
    }
    
    private func addCoverArt(to games: [OEDBGame]) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.image]
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            games.forEach { $0.setBoxImage(url: url) }
            games.last?.save()
            self?.reload()
        }
    }
    
    private func consolidate(_ games: [OEDBGame]) {
        let alert = OEAlert()
        alert.messageText = NSLocalizedString("Consolidating will copy all of the selected games into the OpenEmu Library folder.", comment: "")
        alert.informativeText = NSLocalizedString("This cannot be undone.", comment: "")
        alert.defaultButtonTitle = NSLocalizedString("Consolidate", comment: "")
        alert.alternateButtonTitle = NSLocalizedString("Cancel", comment: "")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        FileConsolidation(database: database, games: games.compactMap(\.permanentID)).run()
    }
    
    // MARK: - Context Menu
    
    func menu(for games: [OEDBGame]) -> [MenuEntry] {
        guard let first = games.first else { return [] }
        let isSingle = games.count == 1
        let hasFiles = games.contains { $0.defaultROM?.filesAvailable ?? false }
        var menu: [MenuEntry] = []
        
        if isSingle {
            menu.append(.item(NSLocalizedString("Play Game", comment: "")) { [weak self] in self?.open(first) })
            menu.append(contentsOf: saveStateMenus(for: first))
            menu.append(.separator)
        }
        menu.append(.submenu(NSLocalizedString("Rating", comment: ""), ratingMenu(for: games)))
        if hasFiles {
            menu.append(.item(NSLocalizedString("Show in Finder", comment: "")) { [weak self] in self?.reveal(games) })
        }
        menu.append(.separator)
        
        if !isSingle || first.status == .ok {
            menu.append(.item(NSLocalizedString("Download Cover Art", comment: "")) { games.forEach { $0.requestCoverDownload() } })
        } else if first.status == .processing {
            menu.append(.item(NSLocalizedString("Cancel Cover Art Download", comment: "")) { first.cancelCoverDownload() })
        }
        menu.append(.item(NSLocalizedString("Add Cover Art from File…", comment: "")) { [weak self] in self?.addCoverArt(to: games) })
        if hasFiles {
            menu.append(.item(NSLocalizedString("Consolidate Files…", comment: "")) { [weak self] in self?.consolidate(games) })
        }
        menu.append(.separator)
        menu.append(.submenu(NSLocalizedString("Add to Collection", comment: ""), collectionMenu(for: games)))
        menu.append(.separator)
        
        if isSingle {
            menu.append(.item(NSLocalizedString("Rename Game", comment: "")) { [weak self] in
                guard let self else { return }
                if model.viewMode == .grid { gridController.beginRenaming() } else { model.editingID = first.objectID }
            })
        }
        let delete = switch (importCollection != nil, isSingle) {
        case (true, true): NSLocalizedString("Remove Game", comment: "")
        case (true, false): NSLocalizedString("Remove Games", comment: "")
        case (false, true): NSLocalizedString("Delete Game", comment: "")
        case (false, false): NSLocalizedString("Delete Games", comment: "")
        }
        menu.append(.item(delete, isDestructive: true) { [weak self] in self?.remove(games) })
        return menu
    }
    
    private func saveStateMenus(for game: OEDBGame) -> [MenuEntry] {
        game.roms.forEach { $0.removeMissingStates() }
        let states = game.roms.flatMap { $0.normalSaveStatesByTimestamp(ascending: false) }
        guard !states.isEmpty else {
            return [.submenu(NSLocalizedString("Play Save State", comment: ""), [.disabled(NSLocalizedString("No Save States available", comment: ""))])]
        }
        func title(_ state: OEDBSaveState) -> String {
            state.name.isEmpty ? state.timestamp?.formatted() ?? "" : state.name
        }
        return [
            .submenu(NSLocalizedString("Play Save State", comment: ""), states.map { state in
                .item(title(state)) {
                    let item = NSMenuItem()
                    item.representedObject = state
                    NSApp.sendAction(#selector(LibraryController.startSelectedGame(saveState:)), to: nil, from: item)
                }
            }),
            .submenu(NSLocalizedString("Delete Save State", comment: ""), states.map { state in
                .item(title(state), isDestructive: true) {
                    if OEAlert.deleteSaveState(name: state.name).runModal() == .alertFirstButtonReturn {
                        state.deleteAndRemoveFiles()
                    }
                }
            }),
        ]
    }
    
    private func ratingMenu(for games: [OEDBGame]) -> [MenuEntry] {
        let ratings = Set(games.map { $0.rating?.intValue ?? 0 })
        return (0...5).map { rating in
            .item(rating == 0 ? NSLocalizedString("None", comment: "") : String(repeating: "★", count: rating),
                  state: ratings.contains(rating) ? (ratings.count == 1 ? .on : .mixed) : .off) { [weak self] in
                self?.model.rate(games, rating)
                self?.update()
            }
        }
    }
    
    private func collectionMenu(for games: [OEDBGame]) -> [MenuEntry] {
        let new = MenuEntry.item(NSLocalizedString("New Collection from Selection", comment: "")) { [weak self] in
            (self?.parent as? LibraryGamesViewController)?.makeNewCollection(with: games)
        }
        let collections = database.collections.compactMap { $0 as? OEDBCollection }
            .filter { type(of: $0) == OEDBCollection.self && $0 !== model.collection }
        return collections.isEmpty ? [new] : [new, .separator] + collections.map { collection in
            .item(collection.name) { [weak self] in self?.add(games, to: collection) }
        }
    }
}

extension GamesViewController: GridSource {
    
    func gridContent(for id: NSManagedObjectID) -> GridCellContent {
        guard let row = model.row(id), row.game.managedObjectContext != nil else { return GridCellContent() }
        let game = row.game
        let badge: GridCellContent.Badge? = switch game.status {
        case .alert: .missingFile
        case .processing, .downloading: .processing
        default: nil
        }
        return GridCellContent(title: row.title, imageURL: game.boxImage?.imageURL,
                               placeholderAspectRatio: game.system?.coverAspectRatio ?? 1,
                               badge: badge, rating: row.rating)
    }
    
    func gridPasteboardWriter(for id: NSManagedObjectID) -> NSPasteboardWriting? { model.row(id)?.game }
    
    func gridMenu(for ids: [NSManagedObjectID]) -> [MenuEntry] { menu(for: model.games(Set(ids))) }
    
    func gridOpen(_ id: NSManagedObjectID) { (model.row(id)?.game).map(open) }
    
    func gridRename(_ id: NSManagedObjectID, to name: String) {
        model.rename(id, to: name)
        update()
    }
    
    func gridRate(_ id: NSManagedObjectID, _ rating: Int) {
        guard let game = model.row(id)?.game else { return }
        model.rate([game], rating)
        update()
    }
    
    func gridSelectionDidChange(_ ids: Set<NSManagedObjectID>) {
        guard !isSyncingSelection else { return }
        isSyncingSelection = true
        model.selection = ids
        isSyncingSelection = false
    }
    
    func gridCanDropOnItem(_ pasteboard: NSPasteboard) -> Bool { NSImage.canInit(with: pasteboard) }
    
    func gridAcceptDrop(_ pasteboard: NSPasteboard, on id: NSManagedObjectID?) -> Bool {
        if let id, let game = model.row(id)?.game, let image = NSImage(pasteboard: pasteboard) {
            game.setBoxImage(image: image)
            game.save()
            reload()
            return true
        }
        return importFiles(from: pasteboard)
    }
}

/// Copies the files of games into the library folder, showing progress with a Stop button.
private final class FileConsolidation {
    
    private let database: OELibraryDatabase
    private let games: [NSManagedObjectID]
    private let lock = NSLock()
    private var isStopped = false
    
    init(database: OELibraryDatabase, games: [NSManagedObjectID]) {
        self.database = database
        self.games = games
    }
    
    func run() {
        let alert = OEAlert()
        alert.messageText = NSLocalizedString("Copying Game Files…", comment: "")
        alert.showsProgressbar = true
        alert.progress = 0
        alert.defaultButtonTitle = NSLocalizedString("Stop", comment: "")
        
        var failure: Error?
        let context = database.makeWriterChildContext()
        // Give the alert time to appear; closing it before it runs would leave it open.
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) { [self] in
            context.performAndWait {
                for (index, id) in games.enumerated() where failure == nil && !lock.withLock({ isStopped }) {
                    do {
                        for rom in OEDBGame.object(with: id, in: context)?.roms ?? [] {
                            _ = try rom.consolidateFiles()
                        }
                    } catch {
                        failure = error
                    }
                    alert.performBlockInModalSession { alert.progress = Double(index + 1) / Double(self.games.count) }
                }
                try? context.save()
                if let writer = context.parent {
                    writer.perform {
                        writer.userInfo[OELibraryDatabase.managedObjectContextHasDirectChangesUserInfoKey] = true
                        try? writer.save()
                    }
                }
            }
            alert.performBlockInModalSession { alert.close(withResult: .alertFirstButtonReturn) }
        }
        alert.runModal()
        lock.withLock { isStopped = true }
        
        if let failure {
            let alert = OEAlert()
            alert.messageText = NSLocalizedString("Consolidating files failed.", comment: "")
            alert.informativeText = failure.localizedDescription
            alert.defaultButtonTitle = NSLocalizedString("OK", comment: "")
            alert.runModal()
        }
    }
}
