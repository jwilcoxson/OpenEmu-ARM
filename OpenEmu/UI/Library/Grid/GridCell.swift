import SwiftUI

/// What a grid cell shows.
struct GridCellContent: Equatable {
    
    enum Badge {
        case missingFile, processing
    }
    
    var title = ""
    var subtitle: String?
    var imageURL: URL?
    /// The height to width ratio of the placeholder shown without an image.
    var placeholderAspectRatio: CGFloat = 0.75
    var badge: Badge?
    /// Nil hides the stars.
    var rating: Int?
}

@Observable
final class GridCellModel {
    var content = GridCellContent()
    var isSelected = false
    var isEmphasized = true
    var isEditing = false
    var isDropTarget = false
    @ObservationIgnored var rename: (String) -> Void = { _ in }
    @ObservationIgnored var endEditing: () -> Void = {}
    @ObservationIgnored var rate: (Int) -> Void = { _ in }
}

struct GridCellView: View {
    
    static let titleHeight: CGFloat = 16
    static let footerHeight: CGFloat = 14
    static let ratingWidth: CGFloat = 70
    
    let model: GridCellModel
    @State private var isHovering = false
    
    var body: some View {
        VStack(spacing: 0) {
            GridThumbnail(content: model.content)
                .overlay {
                    if model.isSelected || model.isDropTarget {
                        RoundedRectangle(cornerRadius: 5)
                            .strokeBorder(model.isEmphasized || model.isDropTarget ? Color(nsColor: .selectedContentBackgroundColor) : Color(nsColor: .unemphasizedSelectedContentBackgroundColor), lineWidth: 4)
                            .padding(-6)
                    }
                }
                .padding(.horizontal, 13)
                .padding(.top, 7)
                .padding(.bottom, 9)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            title.frame(height: Self.titleHeight)
            footer.frame(height: Self.footerHeight)
        }
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(model.isSelected ? .isSelected : [])
    }
    
    @ViewBuilder private var title: some View {
        if model.isEditing {
            RenameField(title: model.content.title, commit: model.rename, end: model.endEditing)
                .multilineTextAlignment(.center)
        } else {
            Text(verbatim: model.content.title)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)
                .help(model.content.title)
        }
    }
    
    @ViewBuilder private var footer: some View {
        if let rating = model.content.rating {
            RatingView(rating: rating, rate: model.rate)
                .opacity(rating > 0 || isHovering ? 1 : 0)
        } else if let subtitle = model.content.subtitle {
            Text(verbatim: subtitle)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        } else {
            Color.clear
        }
    }
}

private struct GridThumbnail: View {
    
    private struct Request: Equatable {
        let url: URL?
        let pixelSize: Int
    }
    
    let content: GridCellContent
    @Environment(\.displayScale) private var scale
    @State private var loaded: (request: Request, image: NSImage?)?
    @State private var width: CGFloat = 160
    
    var body: some View {
        let request = Request(url: content.imageURL, pixelSize: ThumbnailCache.pixelSize(for: width, scale: scale))
        // Until the right size has loaded, show the old size of the same picture.
        let image = request.url.flatMap { ThumbnailCache.shared.cached($0, pixelSize: request.pixelSize) }
            ?? (loaded?.request.url == request.url ? loaded?.image : nil)
        ZStack(alignment: .bottom) {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
            } else {
                placeholder
            }
        }
        .overlay { badge }
        .background {
            GeometryReader { proxy in
                Color.clear.onChange(of: proxy.size, initial: true) { width = max($1.width, $1.height) }
            }
        }
        .task(id: request) {
            guard let url = request.url else { return }
            let image = await ThumbnailCache.shared.image(at: url, pixelSize: request.pixelSize)
            if !Task.isCancelled { loaded = (request, image) }
        }
    }
    
    private var placeholder: some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(.quaternary)
            .strokeBorder(.tertiary)
            .overlay {
                Image(systemName: "gamecontroller").font(.title).foregroundStyle(.tertiary)
            }
            .aspectRatio(1 / max(content.placeholderAspectRatio, 0.1), contentMode: .fit)
    }
    
    @ViewBuilder private var badge: some View {
        switch content.badge {
        case .missingFile:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.largeTitle)
                .foregroundStyle(.orange)
                .shadow(radius: 3)
                .accessibilityLabel(Text("Missing"))
        case .processing:
            ProgressView().controlSize(.small).padding(8).background(.regularMaterial, in: .circle)
        case nil:
            EmptyView()
        }
    }
}

/// A text field that starts focused, saves on Return or when focus leaves, and gives up on Escape.
struct RenameField: View {
    
    @State private var text: String
    @State private var isFinished = false
    @FocusState private var isFocused: Bool
    let commit: (String) -> Void
    let end: () -> Void
    private let original: String
    
    init(title: String, commit: @escaping (String) -> Void, end: @escaping () -> Void) {
        _text = State(initialValue: title)
        original = title
        self.commit = commit
        self.end = end
    }
    
    var body: some View {
        TextField("", text: $text)
            .labelsHidden()
            .textFieldStyle(.plain)
            .background(Color(nsColor: .textBackgroundColor))
            .focused($isFocused)
            .onAppear { DispatchQueue.main.async { isFocused = true } }
            .onSubmit { finish(save: true) }
            .onExitCommand { finish(save: false) }
            .onChange(of: isFocused) { if !isFocused { finish(save: true) } }
    }
    
    private func finish(save: Bool) {
        guard !isFinished else { return }
        isFinished = true
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        end()
        if save, !name.isEmpty, name != original { commit(name) }
    }
}

/// Five stars. Clicking the current rating removes it.
struct RatingView: View {
    
    let rating: Int
    let rate: (Int) -> Void
    
    var body: some View {
        HStack(spacing: 2) {
            ForEach(1...5, id: \.self) { star in
                Button { rate(star == rating ? 0 : star) } label: {
                    Image(systemName: star <= rating ? "star.fill" : "star")
                        .font(.system(size: 9))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(star <= rating ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tertiary))
            }
        }
        .accessibilityElement()
        .accessibilityLabel(NSLocalizedString("Rating", comment: ""))
        .accessibilityValue("\(rating) / 5")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: rate(min(rating + 1, 5))
            case .decrement: rate(max(rating - 1, 0))
            @unknown default: break
            }
        }
    }
}

// MARK: - Hosting

final class GridItem: NSCollectionViewItem {
    
    static let identifier = NSUserInterfaceItemIdentifier("GridItem")
    
    let model = GridCellModel()
    
    override func loadView() {
        view = GridItemView(model: model)
    }
    
    override var isSelected: Bool {
        didSet { updateSelection() }
    }
    
    override var highlightState: NSCollectionViewItem.HighlightState {
        didSet { updateSelection() }
    }
    
    override func prepareForReuse() {
        super.prepareForReuse()
        model.isEditing = false
        model.isDropTarget = false
    }
    
    private func updateSelection() {
        model.isDropTarget = highlightState == .asDropTarget
        let selected = highlightState == .forSelection || (isSelected && highlightState != .forDeselection)
        if model.isSelected != selected { model.isSelected = selected }
    }
}

/// Leaves clicks to the collection view, except where the cell has something of its own to click.
private final class GridItemView: NSView {
    
    private let model: GridCellModel
    
    init(model: GridCellModel) {
        self.model = model
        super.init(frame: .zero)
        let host = NSHostingView(rootView: GridCellView(model: model))
        host.sizingOptions = []
        host.safeAreaRegions = []
        host.frame = bounds
        host.autoresizingMask = [.width, .height]
        addSubview(host)
    }
    
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        let local = convert(point, from: superview)
        let y = isFlipped ? bounds.height - local.y : local.y
        let isOnTitle = y >= GridCellView.footerHeight && y < GridCellView.footerHeight + GridCellView.titleHeight
        let isOnStars = model.content.rating != nil && y < GridCellView.footerHeight && abs(local.x - bounds.midX) <= GridCellView.ratingWidth / 2
        return (model.isEditing && isOnTitle) || isOnStars ? hit : self
    }
}

final class GridHeaderView: NSView, NSCollectionViewElement {
    
    static let identifier = NSUserInterfaceItemIdentifier("GridHeaderView")
    
    private let host = NSHostingView(rootView: Header(title: "", subtitle: ""))
    
    override init(frame: NSRect) {
        super.init(frame: frame)
        host.sizingOptions = []
        host.safeAreaRegions = []
        host.frame = bounds
        host.autoresizingMask = [.width, .height]
        addSubview(host)
    }
    
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    func update(title: String, subtitle: String) {
        host.rootView = Header(title: title, subtitle: subtitle)
    }
    
    struct Header: View {
        
        let title: String
        let subtitle: String
        
        var body: some View {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: title).font(.headline)
                Spacer()
                Text(verbatim: subtitle).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.bar)
            .accessibilityAddTraits(.isHeader)
        }
    }
}
