import AppKit
import Carbon.HIToolbox.Events
import QuickLookUI

/// Adds context menus, renaming, type to select and Quick Look to a collection view.
final class GridCollectionView: NSCollectionView {
    
    weak var controller: GridController?
    
    private var typed = ""
    private var lastTyped = Date.distantPast
    private var windowObservers: NotificationTokens?
    
    // MARK: - Focus
    
    /// Whether the selection should look active.
    var isEmphasized: Bool {
        window?.isKeyWindow == true && window?.firstResponder === self
    }
    
    override func becomeFirstResponder() -> Bool {
        defer { DispatchQueue.main.async { [weak self] in self?.updateEmphasis() } }
        return super.becomeFirstResponder()
    }
    
    override func resignFirstResponder() -> Bool {
        defer { DispatchQueue.main.async { [weak self] in self?.updateEmphasis() } }
        return super.resignFirstResponder()
    }
    
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return windowObservers = nil }
        let observers = NotificationTokens()
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            observers.observe(name, object: window) { [weak self] _ in self?.updateEmphasis() }
        }
        windowObservers = observers
    }
    
    private func updateEmphasis() {
        for case let item as GridItem in visibleItems() where item.model.isEmphasized != isEmphasized {
            item.model.isEmphasized = isEmphasized
        }
    }
    
    // MARK: - Mouse
    
    override func menu(for event: NSEvent) -> NSMenu? {
        guard let path = indexPathForItem(at: convert(event.locationInWindow, from: nil)) else { return nil }
        window?.makeFirstResponder(self)
        if !selectionIndexPaths.contains(path) {
            selectionIndexPaths = [path]
            delegate?.collectionView?(self, didSelectItemsAt: [path])
        }
        guard let controller, let entries = controller.source?.gridMenu(for: controller.orderedSelection), !entries.isEmpty else { return nil }
        return NSMenu(entries)
    }
    
    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        guard event.clickCount == 2, event.modifierFlags.isDisjoint(with: [.command, .shift]) else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard let path = indexPathForItem(at: point), let item = item(at: path), let id = controller?.id(at: path) else { return }
        let y = item.view.frame.maxY - point.y
        if y >= GridCellView.footerHeight, y < GridCellView.footerHeight + GridCellView.titleHeight {
            controller?.beginRenaming()
        } else {
            controller?.source?.gridOpen(id)
        }
    }
    
    // MARK: - Keyboard
    
    override func keyDown(with event: NSEvent) {
        switch Int(event.keyCode) {
        case kVK_Space where !isTyping && canPreview:
            toggleQuickLook()
        case kVK_Return, kVK_ANSI_KeypadEnter:
            controller?.beginRenaming()
        case kVK_Delete, kVK_ForwardDelete:
            NSApp.sendAction(#selector(NSText.delete(_:)), to: nil, from: self)
        default:
            if !typeSelect(event) { super.keyDown(with: event) }
        }
    }
    
    private var isTyping: Bool { Date().timeIntervalSince(lastTyped) < 1 }
    
    private func typeSelect(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.isDisjoint(with: [.command, .control, .function]),
              let characters = event.characters, let scalar = characters.unicodeScalars.first,
              !CharacterSet.controlCharacters.contains(scalar), let controller, let source = controller.source
        else { return false }
        typed = isTyping ? typed + characters : characters
        lastTyped = Date()
        for (section, content) in controller.sections.enumerated() {
            for (index, id) in content.items.enumerated()
            where source.gridContent(for: id).title.range(of: typed, options: [.caseInsensitive, .diacriticInsensitive, .anchored]) != nil {
                let path = IndexPath(item: index, section: section)
                selectionIndexPaths = [path]
                scrollToItems(at: [path], scrollPosition: .nearestHorizontalEdge)
                delegate?.collectionView?(self, didSelectItemsAt: [path])
                return true
            }
        }
        return true
    }
    
    // MARK: - Quick Look
    
    private var previewURLs: [URL] {
        guard let controller else { return [] }
        return controller.orderedSelection.compactMap { controller.source?.gridPreviewURL(for: $0) }
    }
    
    private var canPreview: Bool { !previewURLs.isEmpty }
    
    private func toggleQuickLook() {
        guard let panel = QLPreviewPanel.shared() else { return }
        if panel.isVisible { panel.orderOut(nil) } else { panel.makeKeyAndOrderFront(nil) }
    }
    
    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { canPreview }
    
    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = self
        panel.delegate = self
    }
    
    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = nil
        panel.delegate = nil
    }
}

extension GridCollectionView: QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    
    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { previewURLs.count }
    
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        previewURLs[index] as NSURL
    }
    
    func previewPanel(_ panel: QLPreviewPanel!, sourceFrameOnScreenFor item: QLPreviewItem!) -> NSRect {
        guard let path = selectionIndexPaths.min(), let view = self.item(at: path)?.view, let window else { return .zero }
        return window.convertToScreen(view.convert(view.bounds.insetBy(dx: 13, dy: 30), to: nil))
    }
    
    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard event.type == .keyDown else { return false }
        keyDown(with: event)
        return true
    }
}
