import SwiftUI
import OpenEmuKit

/// Shown when a part of the library is empty. SwiftUI draws it; the view itself is the drop target,
/// because the library controllers validate drops with `NSDraggingInfo`.
@objc(OEBlankSlateView)
final class BlankSlateView: NSView {
    
    enum Content {
        case system(OESystemPlugin)
        case collection(name: String)
        case saveStates
        case screenshots
        case homebrewLoading
        case homebrewError(Error?)
    }
    
    @objc weak var delegate: BlankSlateViewDelegate?
    private let state = BlankSlateState()
    
    /// The system, collection or media category that has nothing to show.
    @objc var representedObject: Any? {
        didSet {
            state.content = switch representedObject {
            case let system as OEDBSystem: system.plugin.map(Content.system) ?? .collection(name: system.name)
            case is OEDBSaveStatesMedia: .saveStates
            case is OEDBScreenshotsMedia: .screenshots
            case let item as SidebarItem: .collection(name: item.sidebarName)
            default: nil
            }
        }
    }
    
    override init(frame: NSRect) {
        super.init(frame: frame)
        setUp()
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setUp()
    }
    
    private func setUp() {
        let host = NSHostingView(rootView: DropTargetSlate(state: state))
        host.sizingOptions = []
        host.frame = bounds
        host.autoresizingMask = [.width, .height]
        addSubview(host)
    }
    
    override var acceptsFirstResponder: Bool { true }
    
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        update(delegate?.blankSlateView(self, validateDrop: sender) ?? [])
    }
    
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        update(delegate?.blankSlateView(self, validateDrop: sender) ?? [])
    }
    
    override func draggingExited(_ sender: NSDraggingInfo?) {
        state.isTargeted = false
    }
    
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        state.isTargeted = false
        return delegate?.blankSlateView(self, acceptDrop: sender) ?? false
    }
    
    private func update(_ operation: NSDragOperation) -> NSDragOperation {
        state.isTargeted = operation != []
        return operation
    }
}

@objc(OEBlankSlateViewDelegate)
protocol BlankSlateViewDelegate: AnyObject {
    func blankSlateView(_ blankSlateView: BlankSlateView, validateDrop sender: NSDraggingInfo) -> NSDragOperation
    func blankSlateView(_ blankSlateView: BlankSlateView, acceptDrop sender: NSDraggingInfo) -> Bool
}

@Observable
final class BlankSlateState {
    var content: BlankSlateView.Content?
    var isTargeted = false
}

private struct DropTargetSlate: View {
    
    let state: BlankSlateState
    
    var body: some View {
        if let content = state.content {
            BlankSlate(content: content)
                .overlay {
                    if state.isTargeted {
                        RoundedRectangle(cornerRadius: 8).strokeBorder(.tint, lineWidth: 2).padding(1)
                    }
                }
        }
    }
}

struct BlankSlate: View {
    
    let content: BlankSlateView.Content
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(spacing: 20) {
                icon.frame(height: 130)
                Text(verbatim: boxText)
                    .font(.system(size: 24))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 427, height: 300)
            .overlay {
                RoundedRectangle(cornerRadius: 24)
                    .strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 3, dash: [12, 8]))
            }
            Text(verbatim: headline)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.secondary)
            details
                .font(.system(size: 12))
                .frame(height: 67, alignment: .top)
        }
        .frame(width: 427)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    
    @ViewBuilder private var icon: some View {
        switch content {
        case .homebrewLoading: ProgressView().controlSize(.extraLarge)
        case .homebrewError: Image("blank_slate_warning")
        case .screenshots: Image("blank_slate_camera")
        case .system, .collection, .saveStates: Image("blank_slate_arrow")
        }
    }
    
    private var boxText: String {
        switch content {
        case .system, .collection: NSLocalizedString("Drag & Drop Games Here", comment: "Blank Slate DnD Here")
        case .saveStates: NSLocalizedString("Drag & Drop Save States Here", comment: "Blank Slate DnD Save States Here")
        case .screenshots: NSLocalizedString("No Screenshots Found", comment: "No screen shots found")
        case .homebrewLoading: NSLocalizedString("Fetching Games…", comment: "Homebrew Blank Slate View Updating Info")
        case .homebrewError: NSLocalizedString("No Internet Connection", comment: "Homebrew Blank Slate View Error Info")
        }
    }
    
    private var headline: String {
        switch content {
        case .system(let plugin): plugin.systemName
        case .collection: NSLocalizedString("Collections", comment: "")
        case .saveStates: NSLocalizedString("Save States", comment: "")
        case .screenshots: NSLocalizedString("Screenshots", comment: "")
        case .homebrewLoading, .homebrewError: NSLocalizedString("Homebrew Games", comment: "")
        }
    }
    
    @ViewBuilder private var details: some View {
        switch content {
        case .system(let plugin):
            HStack(alignment: .top, spacing: 12) {
                Text(systemText(plugin)).lineSpacing(2).frame(maxWidth: .infinity, alignment: .leading)
                Image("blank_slate_core_icon").accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(NSLocalizedString("Core Provided By…", comment: ""))
                    ForEach(OECorePlugin.corePlugins(forSystemIdentifier: plugin.systemIdentifier), id: \.bundleIdentifier) { core in
                        coreLink(core)
                    }
                }
            }
        case .collection(let name):
            Text(String.localizedStringWithFormat(NSLocalizedString("Create a personal game selection. To add to a collection, select a game from your console library and drag it to ’%@’ in the sidebar.", comment: ""), name))
        case .saveStates:
            Text(NSLocalizedString("With OpenEmu you can save your progress at any time using save states. We will even make auto saves for you, when you leave a game. Come back here to get an overview of all your saves.", comment: ""))
        case .screenshots:
            Text(NSLocalizedString("Create your personal collection of screenshots. To take a screenshot, you can use the keyboard shortcut ⌘ + T while playing a game.", comment: ""))
        case .homebrewLoading:
            Text(NSLocalizedString("Check out some excellent homebrew games.", comment: ""))
        case .homebrewError(let error):
            Text(verbatim: error?.localizedDescription ?? "")
        }
    }
    
    @ViewBuilder private func coreLink(_ core: OECorePlugin) -> some View {
        if let string = core.infoDictionary["OEProjectURL"] as? String, let url = URL(string: string) {
            Link(core.displayName, destination: url)
                .bold()
                .help(String.localizedStringWithFormat(NSLocalizedString("Takes you to the %@ project website", comment: "Weblink tooltip"), core.displayName))
        } else {
            Text(verbatim: core.displayName).bold()
        }
    }
    
    private func systemText(_ plugin: OESystemPlugin) -> AttributedString {
        guard plugin.supportsDiscsWithDescriptorFile else {
            return AttributedString(String.localizedStringWithFormat(NSLocalizedString("%@ games you add to OpenEmu will appear in this Console Library", comment: ""), plugin.systemName))
        }
        let guide = NSLocalizedString("this guide", comment: "")
        var text = AttributedString(String.localizedStringWithFormat(NSLocalizedString("%@ games will appear here. Check out %@ on how to add disc-based games.", comment: ""), plugin.systemName, guide))
        if let range = text.range(of: guide) {
            text[range].link = .userGuideCDBasedGames
        }
        return text
    }
}
