import AppKit
import CoreData
import QuickLookUI

struct GridSection: Equatable {
    var title: String?
    var subtitle = ""
    var items: [NSManagedObjectID]
}

/// Supplies a `GridController` with what it shows and carries out what the user does there.
protocol GridSource: AnyObject {
    func gridContent(for id: NSManagedObjectID) -> GridCellContent
    func gridPasteboardWriter(for id: NSManagedObjectID) -> NSPasteboardWriting?
    func gridMenu(for ids: [NSManagedObjectID]) -> [MenuEntry]
    func gridOpen(_ id: NSManagedObjectID)
    func gridRename(_ id: NSManagedObjectID, to name: String)
    func gridRate(_ id: NSManagedObjectID, _ rating: Int)
    func gridSelectionDidChange(_ ids: Set<NSManagedObjectID>)
    /// The file Quick Look shows, or nil if it doesn't apply.
    func gridPreviewURL(for id: NSManagedObjectID) -> URL?
    /// - Parameter id: The item under the pointer, or nil for a drop on the background.
    func gridAcceptDrop(_ pasteboard: NSPasteboard, on id: NSManagedObjectID?) -> Bool
    /// Whether a drop can go onto a single item, rather than the whole grid.
    func gridCanDropOnItem(_ pasteboard: NSPasteboard) -> Bool
}

extension GridSource {
    func gridRate(_ id: NSManagedObjectID, _ rating: Int) {}
    func gridPreviewURL(for id: NSManagedObjectID) -> URL? { nil }
    func gridCanDropOnItem(_ pasteboard: NSPasteboard) -> Bool { false }
}

/// The library's grid: a collection view for selection, dragging and keyboard control, with SwiftUI cells.
final class GridController: NSViewController {
    
    static let baseItemSize = NSSize(width: 168, height: 143)
    
    weak var source: GridSource?
    private(set) var sections: [GridSection] = []
    
    let collectionView = GridCollectionView()
    private let layout = NSCollectionViewFlowLayout()
    private let scrollView = NSScrollView()
    
    init(source: GridSource) {
        self.source = source
        super.init(nibName: nil, bundle: nil)
    }
    
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func loadView() {
        layout.itemSize = Self.baseItemSize
        layout.minimumInteritemSpacing = 10
        layout.minimumLineSpacing = 24
        layout.sectionInset = NSEdgeInsets(top: 24, left: 24, bottom: 32, right: 24)
        layout.sectionHeadersPinToVisibleBounds = true
        
        collectionView.collectionViewLayout = layout
        collectionView.isSelectable = true
        collectionView.allowsMultipleSelection = true
        collectionView.allowsEmptySelection = true
        collectionView.backgroundColors = [.controlBackgroundColor]
        collectionView.register(GridItem.self, forItemWithIdentifier: GridItem.identifier)
        collectionView.register(GridHeaderView.self, forSupplementaryViewOfKind: NSCollectionView.elementKindSectionHeader, withIdentifier: GridHeaderView.identifier)
        collectionView.registerForDraggedTypes([.fileURL, .png, .tiff])
        collectionView.setDraggingSourceOperationMask(.copy, forLocal: true)
        collectionView.setDraggingSourceOperationMask(.copy, forLocal: false)
        collectionView.controller = self
        collectionView.dataSource = self
        collectionView.delegate = self
        
        scrollView.documentView = collectionView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        view = scrollView
    }
    
    // MARK: - Content
    
    /// Shows new sections, keeping the selection and scroll position. If only the details of items
    /// changed, just the visible cells are updated.
    func show(_ newSections: [GridSection]) {
        loadViewIfNeeded()
        guard newSections != sections else { return refreshVisibleItems() }
        let selected = selectedIDs
        sections = newSections
        collectionView.reloadData()
        select(selected, scroll: false)
    }
    
    func refreshVisibleItems() {
        for case let item as GridItem in collectionView.visibleItems() {
            if let path = collectionView.indexPath(for: item), let id = id(at: path) {
                configure(item, id)
            }
        }
    }
    
    private func configure(_ item: GridItem, _ id: NSManagedObjectID) {
        guard let source else { return }
        let content = source.gridContent(for: id)
        if item.model.content != content { item.model.content = content }
        item.model.isEmphasized = collectionView.isEmphasized
        item.model.rename = { [weak source] in source?.gridRename(id, to: $0) }
        item.model.rate = { [weak source] in source?.gridRate(id, $0) }
        item.model.endEditing = { [weak self, weak item] in
            item?.model.isEditing = false
            guard let self else { return }
            view.window?.makeFirstResponder(collectionView)
        }
    }
    
    func setZoom(_ zoom: CGFloat) {
        loadViewIfNeeded()
        let size = NSSize(width: (Self.baseItemSize.width * zoom).rounded(), height: (Self.baseItemSize.height * zoom).rounded())
        guard layout.itemSize != size else { return }
        layout.itemSize = size
    }
    
    func id(at path: IndexPath) -> NSManagedObjectID? {
        guard sections.indices.contains(path.section), sections[path.section].items.indices.contains(path.item) else { return nil }
        return sections[path.section].items[path.item]
    }
    
    // MARK: - Selection
    
    /// The selected items, in the order they are shown.
    var orderedSelection: [NSManagedObjectID] {
        collectionView.selectionIndexPaths.sorted().compactMap(id(at:))
    }
    
    var selectedIDs: Set<NSManagedObjectID> { Set(orderedSelection) }
    
    func select(_ ids: Set<NSManagedObjectID>, scroll: Bool) {
        loadViewIfNeeded()
        var paths = Set<IndexPath>()
        if !ids.isEmpty {
            for (section, content) in sections.enumerated() {
                for (item, id) in content.items.enumerated() where ids.contains(id) {
                    paths.insert(IndexPath(item: item, section: section))
                }
            }
        }
        if collectionView.selectionIndexPaths != paths { collectionView.selectionIndexPaths = paths }
        if scroll, let first = paths.min() {
            view.layoutSubtreeIfNeeded()
            collectionView.scrollToItems(at: [first], scrollPosition: .nearestHorizontalEdge.union(.centeredVertically))
        }
    }
    
    func beginRenaming() {
        guard collectionView.selectionIndexPaths.count == 1, let path = collectionView.selectionIndexPaths.first,
              let item = collectionView.item(at: path) as? GridItem else { return }
        item.model.isEditing = true
    }
    
    fileprivate func selectionChanged() {
        source?.gridSelectionDidChange(selectedIDs)
        if QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(), panel.isVisible, panel.dataSource === collectionView {
            panel.reloadData()
        }
    }
}

extension GridController: NSCollectionViewDataSource, NSCollectionViewDelegateFlowLayout {
    
    func numberOfSections(in collectionView: NSCollectionView) -> Int { sections.count }
    
    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        sections[section].items.count
    }
    
    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: GridItem.identifier, for: indexPath) as! GridItem
        if let id = id(at: indexPath) { configure(item, id) }
        return item
    }
    
    func collectionView(_ collectionView: NSCollectionView, viewForSupplementaryElementOfKind kind: NSCollectionView.SupplementaryElementKind, at indexPath: IndexPath) -> NSView {
        guard kind == NSCollectionView.elementKindSectionHeader else { return NSView() }
        let header = collectionView.makeSupplementaryView(ofKind: kind, withIdentifier: GridHeaderView.identifier, for: indexPath) as! GridHeaderView
        let section = sections[indexPath.section]
        header.update(title: section.title ?? "", subtitle: section.subtitle)
        return header
    }
    
    func collectionView(_ collectionView: NSCollectionView, layout collectionViewLayout: NSCollectionViewLayout, referenceSizeForHeaderInSection section: Int) -> NSSize {
        NSSize(width: 0, height: sections[section].title == nil ? 0 : 34)
    }
    
    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) { selectionChanged() }
    func collectionView(_ collectionView: NSCollectionView, didDeselectItemsAt indexPaths: Set<IndexPath>) { selectionChanged() }
    
    // MARK: Dragging
    
    func collectionView(_ collectionView: NSCollectionView, canDragItemsAt indexPaths: Set<IndexPath>, with event: NSEvent) -> Bool { true }
    
    func collectionView(_ collectionView: NSCollectionView, pasteboardWriterForItemAt indexPath: IndexPath) -> NSPasteboardWriting? {
        id(at: indexPath).flatMap { source?.gridPasteboardWriter(for: $0) }
    }
    
    func collectionView(_ collectionView: NSCollectionView, draggingSession session: NSDraggingSession, willBeginAt screenPoint: NSPoint, forItemsAt indexPaths: Set<IndexPath>) {
        // AppKit hides the dragged items; keep them in place.
        indexPaths.forEach { collectionView.item(at: $0)?.view.isHidden = false }
    }
    
    func collectionView(_ collectionView: NSCollectionView, validateDrop info: NSDraggingInfo, proposedIndexPath path: AutoreleasingUnsafeMutablePointer<NSIndexPath>, dropOperation operation: UnsafeMutablePointer<NSCollectionView.DropOperation>) -> NSDragOperation {
        guard info.draggingSource as? NSView !== collectionView, let source else { return [] }
        let isImage = source.gridCanDropOnItem(info.draggingPasteboard)
        guard isImage || info.draggingPasteboard.types?.contains(.fileURL) == true else { return [] }
        let point = collectionView.convert(info.draggingLocation, from: nil)
        if isImage, let hovered = collectionView.indexPathForItem(at: point) {
            path.pointee = hovered as NSIndexPath
            operation.pointee = .on
        } else {
            operation.pointee = .before
        }
        return .copy
    }
    
    func collectionView(_ collectionView: NSCollectionView, acceptDrop info: NSDraggingInfo, indexPath: IndexPath, dropOperation: NSCollectionView.DropOperation) -> Bool {
        source?.gridAcceptDrop(info.draggingPasteboard, on: dropOperation == .on ? id(at: indexPath) : nil) ?? false
    }
}
