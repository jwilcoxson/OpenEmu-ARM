import AppKit
import CoreData

/// Something made while playing: a save state or a screenshot.
protocol MediaItem: OEDBItem {
    var rom: OEDBRom? { get }
    var timestamp: Date? { get }
    var mediaTitle: String { get }
    var thumbnailURL: URL { get }
    /// The file copied, dragged and shown in the Finder.
    var fileURL: URL { get }
}

extension OEDBSaveState: MediaItem {
    var mediaTitle: String { displayName }
    var thumbnailURL: URL { screenshotURL }
    var fileURL: URL { url.absoluteURL }
}

extension OEDBScreenshot: MediaItem {
    var mediaTitle: String { name }
    var thumbnailURL: URL { url.absoluteURL }
    var fileURL: URL { url.absoluteURL }
}

/// The Save States and Screenshots categories: a grid grouped by game.
final class MediaViewController: LibraryPaneController, NSMenuItemValidation, LibrarySubviewControllerSaveStateSelection {
    
    enum Kind {
        case saveStates, screenshots
    }
    
    private static let searchScopes = [
        ("Everything", ["rom.game.gameTitle", "rom.game.name", "rom.game.system.lastLocalizedName", "name"]),
        ("Name", ["name"]),
        ("Game Name", ["rom.game.gameTitle", "rom.game.name"]),
        ("System", ["rom.game.system.lastLocalizedName"]),
    ]
    
    private let kind: Kind
    private let entityName: String
    private let savedSelection: SavedSelection
    private var items: [NSManagedObjectID: any MediaItem] = [:]
    private var isEmpty = true
    private var searchTerm = ""
    private var searchScope = 0
    private lazy var gridController = GridController(source: self)
    
    init(kind: Kind, database: OELibraryDatabase) {
        self.kind = kind
        entityName = kind == .saveStates ? OEDBSaveState.entityName : OEDBScreenshot.entityName
        savedSelection = SavedSelection(key: "\(entityName)_OESelectedMediaKey")
        super.init(database: database)
    }
    
    override var grid: GridController? { gridController }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        addChild(gridController)
        blankSlate.representedObject = kind == .saveStates ? OEDBSaveStatesMedia.shared : OEDBScreenshotsMedia.shared
        reload()
        gridController.select(savedSelection.load(in: database.mainThreadContext), scroll: false)
    }
    
    override func viewDidAppear() {
        super.viewDidAppear()
        gridController.setZoom(CGFloat(UserDefaults.standard.float(forKey: Self.gridSizeKey)))
        // The Debug settings can change which save states are listed.
        reload()
        updateToolbar()
        gridController.select(gridController.selectedIDs, scroll: true)
    }
    
    private func updateToolbar() {
        guard let toolbar else { return }
        toolbar.update(viewMode: -1, canChangeViewMode: false, canResizeGrid: !isEmpty, canSearch: !isEmpty)
        toolbar.addButton.isEnabled = false
        toolbar.searchField.searchMenuTemplate = searchMenu
        toolbar.searchField.stringValue = searchTerm
    }
    
    // MARK: - Content
    
    override func reload() {
        super.reload()
        let request = NSFetchRequest<OEDBItem>(entityName: entityName)
        let base = kind == .saveStates ? OEDBSaveStatesMedia.shared.baseFilterPredicate : NSPredicate(value: true)
        request.predicate = base
        let context = database.mainThreadContext
        let wasEmpty = isEmpty
        isEmpty = ((try? context.count(for: request)) ?? 0) == 0
        
        request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [base, searchPredicate])
        request.sortDescriptors = [NSSortDescriptor(key: "rom.game.name", ascending: true), NSSortDescriptor(key: "timestamp", ascending: true)]
        let found = (try? context.fetch(request))?.compactMap { $0 as? any MediaItem } ?? []
        items = Dictionary(found.map { ($0.objectID, $0) }, uniquingKeysWith: { first, _ in first })
        
        gridController.show(found.chunked { $0.rom?.game === $1.rom?.game }.map { group in
            let game = group[0].rom?.game
            return GridSection(title: game?.displayName ?? NSLocalizedString("Screenshots of Deleted Games", comment: ""),
                               subtitle: game?.system?.name ?? "", items: group.map(\.objectID))
        })
        display(isEmpty ? blankSlate : gridController.view)
        if isEmpty != wasEmpty { updateToolbar() }
    }
    
    private var searchPredicate: NSPredicate {
        let words = searchTerm.split(separator: " ")
        guard !words.isEmpty else { return NSPredicate(value: true) }
        return NSCompoundPredicate(orPredicateWithSubpredicates: Self.searchScopes[searchScope].1.map { key in
            NSCompoundPredicate(andPredicateWithSubpredicates: words.map { NSPredicate(format: "%K contains[cd] %@", key, String($0)) })
        })
    }
    
    private var selectedItems: [any MediaItem] { gridController.orderedSelection.compactMap { items[$0] } }
    
    var selectedSaveStates: [OEDBSaveState] { selectedItems.compactMap { $0 as? OEDBSaveState } }
    
    // MARK: - Search
    
    private var searchMenu: NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: NSLocalizedString("Filter by:", comment: "Search field menu, first item, instructional"), action: nil, keyEquivalent: "")
        for (index, scope) in Self.searchScopes.enumerated() {
            let item = menu.addItem(withTitle: NSLocalizedString(scope.0, comment: "Search field filter selection title"), action: #selector(changeSearchScope(_:)), keyEquivalent: "")
            item.target = self
            item.tag = index
            item.indentationLevel = 1
            item.state = index == searchScope ? .on : .off
        }
        return menu
    }
    
    @objc private func changeSearchScope(_ sender: NSMenuItem) {
        searchScope = sender.tag
        toolbar?.searchField.searchMenuTemplate = searchMenu
        reload()
    }
    
    @IBAction func search(_ sender: Any?) {
        guard let text = toolbar?.searchField.stringValue else { return }
        searchTerm = text
        reload()
    }
    
    // MARK: - Actions
    
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(copy(_:)), #selector(delete(_:)), #selector(showInFinder(_:)): !selectedItems.isEmpty
        case #selector(startSelectedGame(_:)): selectedSaveStates.count == 1
        default: true
        }
    }
    
    @IBAction func startSelectedGame(_ sender: Any?) {
        NSApp.sendAction(#selector(LibraryController.startSaveState(_:)), to: nil, from: self)
    }
    
    @IBAction func showInFinder(_ sender: Any?) {
        NSWorkspace.shared.activateFileViewerSelecting(selectedItems.map(\.fileURL))
    }
    
    @IBAction func copy(_ sender: Any?) {
        guard !selectedItems.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(selectedItems.map { $0.fileURL as NSURL })
    }
    
    @IBAction override func delete(_ sender: Any?) {
        let selected = selectedItems
        guard let first = selected.first else { return }
        let alert: OEAlert = switch kind {
        case .saveStates: selected.count == 1 ? .deleteSaveState(name: first.mediaTitle) : .deleteSaveStates(count: selected.count)
        case .screenshots: selected.count == 1 ? .deleteScreenshot(name: first.mediaTitle) : .deleteScreenshots(count: selected.count)
        }
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        for item in selected {
            if let state = item as? OEDBSaveState { state.deleteAndRemoveFiles() } else { item.delete() }
        }
        try? database.mainThreadContext.save()
        reload()
    }
    
    private func share(_ items: [any MediaItem]) {
        guard let path = gridController.collectionView.selectionIndexPaths.min(),
              let view = gridController.collectionView.item(at: path)?.view else { return }
        NSSharingServicePicker(items: items.map(\.fileURL)).show(relativeTo: view.bounds, of: view, preferredEdge: .minX)
    }
}

extension MediaViewController: GridSource {
    
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.doesRelativeDateFormatting = true
        formatter.dateStyle = .medium
        formatter.timeStyle = .medium
        return formatter
    }()
    
    func gridContent(for id: NSManagedObjectID) -> GridCellContent {
        guard let item = items[id], item.managedObjectContext != nil else { return GridCellContent() }
        return GridCellContent(title: item.mediaTitle, subtitle: item.timestamp.map(Self.dateFormatter.string) ?? "", imageURL: item.thumbnailURL)
    }
    
    func gridPasteboardWriter(for id: NSManagedObjectID) -> NSPasteboardWriting? {
        items[id].map { $0.fileURL as NSURL }
    }
    
    func gridMenu(for ids: [NSManagedObjectID]) -> [MenuEntry] {
        let selected = ids.compactMap { items[$0] }
        let isSingle = selected.count == 1
        var menu: [MenuEntry] = []
        if kind == .screenshots {
            menu.append(.item(NSLocalizedString("SHARE_STANDARD_MENU_ITEM_TITLE", comment: "Share menu item, see Finder or ShareKit.loctable")) { [weak self] in self?.share(selected) })
        } else if isSingle {
            menu.append(.item(NSLocalizedString("Play Save State", comment: "SaveState View Context menu")) { [weak self] in self?.startSelectedGame(nil) })
        }
        if isSingle {
            menu.append(.item(NSLocalizedString("Rename", comment: "SaveState View Context menu")) { [weak self] in self?.gridController.beginRenaming() })
        }
        menu.append(.item(NSLocalizedString("Show in Finder", comment: "SaveState View Context menu")) { [weak self] in self?.showInFinder(nil) })
        let delete = switch kind {
        case .saveStates: isSingle ? NSLocalizedString("Delete Save State", comment: "SaveState View Context menu") : NSLocalizedString("Delete Save States", comment: "SaveState View Context menu (plural)")
        case .screenshots: isSingle ? NSLocalizedString("Delete Screenshot", comment: "Screenshot View Context menu") : NSLocalizedString("Delete Screenshots", comment: "Screenshot View Context menu (plural)")
        }
        menu.append(.item(delete, isDestructive: true) { [weak self] in self?.delete(nil) })
        return menu
    }
    
    func gridOpen(_ id: NSManagedObjectID) {
        switch kind {
        case .saveStates: startSelectedGame(nil)
        case .screenshots: showInFinder(nil)
        }
    }
    
    func gridRename(_ id: NSManagedObjectID, to name: String) {
        switch items[id] {
        case let state as OEDBSaveState:
            guard !name.hasPrefix(OEDBSaveState.specialNamePrefix),
                  !state.isSpecialState || OEAlert.renameSpecialSaveState().runModal() == .alertFirstButtonReturn else { break }
            state.name = name
            state.moveToDefaultLocation()
            if !state.writeToDisk() {
                NSLog("Writing save state '%@' failed. It should be deleted!", name)
            }
            state.save()
        case let screenshot as OEDBScreenshot:
            screenshot.name = name
            screenshot.updateFile()
            screenshot.save()
        default: break
        }
        gridController.refreshVisibleItems()
    }
    
    func gridSelectionDidChange(_ ids: Set<NSManagedObjectID>) {
        savedSelection.save(selectedItems)
    }
    
    func gridPreviewURL(for id: NSManagedObjectID) -> URL? {
        kind == .screenshots ? items[id]?.fileURL : nil
    }
    
    func gridAcceptDrop(_ pasteboard: NSPasteboard, on id: NSManagedObjectID?) -> Bool {
        importFiles(from: pasteboard)
    }
}

extension Array {
    /// Splits the array wherever two neighbours don't belong together.
    func chunked(by belongTogether: (Element, Element) -> Bool) -> [[Element]] {
        reduce(into: []) { groups, element in
            if let last = groups.last?.last, belongTogether(last, element) {
                groups[groups.count - 1].append(element)
            } else {
                groups.append([element])
            }
        }
    }
}
