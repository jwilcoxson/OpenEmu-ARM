import SwiftUI

/// One context menu item, so the grid's `NSMenu` and the list's SwiftUI menu share a definition.
struct MenuEntry {
    
    var title = ""
    var state = NSControl.StateValue.off
    var isDestructive = false
    var isEnabled = true
    var children: [MenuEntry]?
    var isSeparator = false
    var action: () -> Void = {}
    
    static let separator = MenuEntry(isSeparator: true)
    
    static func item(_ title: String, state: NSControl.StateValue = .off, isDestructive: Bool = false, action: @escaping () -> Void) -> MenuEntry {
        MenuEntry(title: title, state: state, isDestructive: isDestructive, action: action)
    }
    
    static func submenu(_ title: String, _ children: [MenuEntry]) -> MenuEntry {
        MenuEntry(title: title, children: children)
    }
    
    static func disabled(_ title: String) -> MenuEntry {
        MenuEntry(title: title, isEnabled: false)
    }
}

extension NSMenu {
    
    convenience init(_ entries: [MenuEntry]) {
        self.init()
        autoenablesItems = false
        items = entries.map { entry in
            guard !entry.isSeparator else { return .separator() }
            let item = ClosureMenuItem(entry.title, action: entry.action)
            item.state = entry.state
            item.isEnabled = entry.isEnabled
            item.submenu = entry.children.map(NSMenu.init)
            return item
        }
    }
}

private final class ClosureMenuItem: NSMenuItem {
    
    private let closure: () -> Void
    
    init(_ title: String, action: @escaping () -> Void) {
        closure = action
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }
    
    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    @objc private func run() {
        closure()
    }
}

struct MenuEntries: View {
    
    let entries: [MenuEntry]
    
    var body: some View {
        ForEach(entries.indices, id: \.self) { index in
            let entry = entries[index]
            if entry.isSeparator {
                Divider()
            } else if let children = entry.children {
                Menu(entry.title) { AnyView(MenuEntries(entries: children)) }
            } else if entry.state != .off {
                Toggle(entry.title, isOn: Binding(get: { true }, set: { _ in entry.action() }))
            } else {
                Button(entry.title, role: entry.isDestructive ? .destructive : nil, action: entry.action)
                    .disabled(!entry.isEnabled)
            }
        }
    }
}
