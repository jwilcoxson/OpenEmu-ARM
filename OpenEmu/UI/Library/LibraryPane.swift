import AppKit

/// Shared by the library's grid categories: shows either the content or a blank slate, imports
/// dropped files and handles the grid size controls.
class LibraryPaneController: NSViewController, BlankSlateViewDelegate {
    
    static let gridSizeKey = "lastGridSize"
    
    let database: OELibraryDatabase
    let blankSlate = BlankSlateView()
    private var pendingReload: Timer?
    let tokens = NotificationTokens()
    
    init(database: OELibraryDatabase) {
        self.database = database
        super.init(nibName: nil, bundle: nil)
    }
    
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func loadView() {
        view = NSView()
        view.autoresizingMask = [.width, .height]
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        blankSlate.delegate = self
        blankSlate.registerForDraggedTypes([.fileURL])
        tokens.observe(.NSManagedObjectContextDidSave, object: database.mainThreadContext) { [weak self] _ in self?.reloadSoon() }
        tokens.observe(.libraryLocationDidChange) { [weak self] _ in self?.reload() }
    }
    
    override func viewDidAppear() {
        super.viewDidAppear()
        toolbar?.gridSizeSlider.floatValue = UserDefaults.standard.float(forKey: Self.gridSizeKey)
    }
    
    var toolbar: LibraryToolbar? { view.window?.toolbar as? LibraryToolbar }
    
    /// The grid whose size the toolbar and View menu change.
    var grid: GridController? { nil }
    
    /// Imports save many times in a row; reload once they pause.
    func reloadSoon() {
        guard pendingReload == nil else { return }
        pendingReload = .scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in self?.reload() }
    }
    
    func reload() {
        pendingReload?.invalidate()
        pendingReload = nil
    }
    
    /// Fills the pane with one view, moving keyboard focus along if it was in here.
    func display(_ newView: NSView) {
        guard newView.superview !== view else { return }
        let hadFocus = (view.window?.firstResponder as? NSView)?.isDescendant(of: view) ?? false
        view.subviews.forEach { $0.removeFromSuperview() }
        newView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(newView)
        // Lists scroll below the toolbar; a blank slate stays clear of it.
        let top = newView === blankSlate ? view.safeAreaLayoutGuide.topAnchor : view.topAnchor
        NSLayoutConstraint.activate([
            newView.topAnchor.constraint(equalTo: top),
            newView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            newView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            newView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        if hadFocus { focusContent() }
    }
    
    func focusContent() {
        view.window?.makeFirstResponder(view.subviews.first === grid?.view ? grid?.collectionView : view.subviews.first)
    }
    
    // MARK: - Grid Size
    
    private func zoom(by change: Float?) {
        guard let slider = toolbar?.gridSizeSlider else { return }
        if let change { slider.floatValue += change }
        UserDefaults.standard.set(slider.floatValue, forKey: Self.gridSizeKey)
        grid?.setZoom(CGFloat(slider.floatValue))
    }
    
    /// Menu items use a smaller step than the toolbar.
    private func step(_ sender: Any?) -> Float {
        (sender as? NSMenuItem)?.tag == 199 ? 0.25 : 0.5
    }
    
    @IBAction func changeGridSize(_ sender: Any?) { zoom(by: nil) }
    @IBAction func decreaseGridSize(_ sender: Any?) { zoom(by: -step(sender)) }
    @IBAction func increaseGridSize(_ sender: Any?) { zoom(by: step(sender)) }
    
    // MARK: - Importing
    
    /// The collection dropped games are added to.
    var importCollection: OEDBCollection? { nil }
    
    func importFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        database.importer.importItems(at: urls, intoCollectionWith: importCollection?.permanentID)
    }
    
    func importFiles(from pasteboard: NSPasteboard) -> Bool {
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty else { return false }
        importFiles(urls)
        return true
    }
    
    func blankSlateView(_ blankSlateView: BlankSlateView, validateDrop sender: NSDraggingInfo) -> NSDragOperation {
        sender.draggingPasteboard.types?.contains(.fileURL) == true ? .copy : []
    }
    
    func blankSlateView(_ blankSlateView: BlankSlateView, acceptDrop sender: NSDraggingInfo) -> Bool {
        importFiles(from: sender.draggingPasteboard)
    }
}

/// Remembers which items were selected, across launches.
struct SavedSelection {
    
    let key: String
    
    func save(_ items: [OEDBItem]) {
        let data = items.compactMap { try? NSKeyedArchiver.archivedData(withRootObject: $0.permanentIDURI as NSURL, requiringSecureCoding: true) }
        UserDefaults.standard.set(data, forKey: key)
    }
    
    func load(in context: NSManagedObjectContext) -> Set<NSManagedObjectID> {
        guard let coordinator = context.persistentStoreCoordinator else { return [] }
        let data = UserDefaults.standard.array(forKey: key) as? [Data] ?? []
        return Set(data.compactMap {
            (try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSURL.self, from: $0)).flatMap { coordinator.managedObjectID(forURIRepresentation: $0 as URL) }
        })
    }
}
