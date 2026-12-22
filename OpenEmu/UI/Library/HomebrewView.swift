import SwiftUI
import OpenEmuKit

/// The Homebrew category of the library window.
final class HomebrewViewController: NSHostingController<HomebrewView> {
    
    private let model: HomebrewModel
    
    init(database: OELibraryDatabase) {
        model = HomebrewModel(database: database)
        super.init(rootView: HomebrewView(model: model))
        sizingOptions = []
        model.play = { NSApp.sendAction(#selector(MainWindowController.startGame(_:)), to: nil, from: $0) }
    }
    
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func viewDidAppear() {
        super.viewDidAppear()
        (view.window?.toolbar as? LibraryToolbar)?.disableLibraryControls()
        // Also retries after an error, by switching to another category and back.
        model.loadIfNeeded()
    }
}

@Observable
final class HomebrewModel {
    
    enum State {
        case loading
        case failed(Error)
        case loaded(HomebrewFeed)
    }
    
    private(set) var state = State.loading
    @ObservationIgnored var play: (OEDBGame) -> Void = { _ in }
    @ObservationIgnored private let database: OELibraryDatabase
    @ObservationIgnored private var task: Task<Void, Never>?
    
    init(database: OELibraryDatabase) {
        self.database = database
    }
    
    func loadIfNeeded() {
        if case .loaded = state { return }
        guard task == nil else { return }
        state = .loading
        task = Task { @MainActor in
            do {
                state = .loaded(try await HomebrewFeed.load())
            } catch {
                state = .failed(error)
            }
            task = nil
        }
    }
    
    /// The catalogue also lists systems this app has no core for.
    func canPlay(_ systemIdentifier: String) -> Bool {
        !OECorePlugin.corePlugins(forSystemIdentifier: systemIdentifier).isEmpty
    }
    
    func systemName(_ identifier: String) -> String {
        OEDBSystem.system(for: identifier, in: database.mainThreadContext)?.lastLocalizedName ?? identifier
    }
    
    /// Adds the game to the library if needed, then starts it. The game file is downloaded on launch.
    func start(_ homebrew: HomebrewGame) {
        let context = database.mainThreadContext
        let game: OEDBGame
        if let existing = (try? OEDBRom.rom(withMD5HashString: homebrew.md5, in: context))?.game {
            game = existing
        } else {
            let rom = OEDBRom(entity: OEDBRom.entityDescription(in: context), insertInto: context)
            rom.sourceURL = homebrew.fileURL
            rom.archiveFileIndex = homebrew.fileIndex as NSNumber
            rom.md5 = homebrew.md5.lowercased()
            
            game = OEDBGame(entity: OEDBGame.entityDescription(in: context), insertInto: context)
            game.roms = [rom]
            game.name = homebrew.name
            game.system = OEDBSystem.system(for: homebrew.systemIdentifier, in: context)
            if let image = homebrew.images.first {
                game.setBoxImage(url: image)
            }
        }
        game.save()
        play(game)
    }
}

struct HomebrewView: View {
    
    let model: HomebrewModel
    
    var body: some View {
        switch model.state {
        case .loading: BlankSlate(content: .homebrewLoading)
        case .failed(let error): BlankSlate(content: .homebrewError(error))
        case .loaded(let feed): catalogue(feed)
        }
    }
    
    private func catalogue(_ feed: HomebrewFeed) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16, pinnedViews: .sectionHeaders) {
                Section {
                    HStack(alignment: .top, spacing: 20) {
                        ForEach(feed.featured.filter { model.canPlay($0.systemIdentifier) }) { game in
                            VStack {
                                HomebrewScreenshots(urls: game.images)
                                    .frame(height: 170)
                                    .onTapGesture(count: 2) { model.start(game) }
                                Text(verbatim: game.name).bold()
                                playButton(game)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                } header: {
                    header(NSLocalizedString("Featured Games", comment: ""))
                }
                ForEach(feed.sections.filter { model.canPlay($0.id) }) { section in
                    Section {
                        ForEach(section.games) { game in
                            row(game)
                            Divider()
                        }
                    } header: {
                        header(model.systemName(section.id))
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
    }
    
    private func header(_ title: String) -> some View {
        Text(verbatim: title)
            .font(.headline)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
            .background(.background)
            .accessibilityAddTraits(.isHeader)
    }
    
    private func row(_ game: HomebrewGame) -> some View {
        HStack(alignment: .top, spacing: 16) {
            HomebrewScreenshots(urls: game.images)
                .frame(width: 190, height: 150)
                .onTapGesture(count: 2) { model.start(game) }
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: game.name).font(.title3.bold())
                HStack {
                    Text(verbatim: game.systemShortName)
                    if let released = game.released {
                        Text(released, format: .dateTime.year())
                    }
                    if let website = game.website {
                        Link(game.developer, destination: website)
                    } else {
                        Text(verbatim: game.developer)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                Text(verbatim: game.gameDescription)
                    .textSelection(.enabled)
                playButton(game)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    
    private func playButton(_ game: HomebrewGame) -> some View {
        Button(localized("Play Game", in: .menu), systemImage: "play.fill") { model.start(game) }
            .accessibilityLabel(Text(verbatim: "\(localized("Play Game", in: .menu)), \(game.name)"))
    }
}

/// A game's screenshots, one at a time, with dots to switch between them.
private struct HomebrewScreenshots: View {
    
    let urls: [URL]
    @State private var index = 0
    
    var body: some View {
        VStack(spacing: 6) {
            AsyncImage(url: urls.indices.contains(index) ? urls[index] : nil) { phase in
                if let image = phase.image {
                    image.resizable().interpolation(.none).scaledToFit()
                } else if phase.error != nil {
                    Image(systemName: "photo").foregroundStyle(.secondary)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if urls.count > 1 {
                HStack(spacing: 6) {
                    ForEach(urls.indices, id: \.self) { page in
                        Button { index = page } label: {
                            Circle().fill(page == index ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                                .frame(width: 7, height: 7)
                                .contentShape(.rect.inset(by: -3))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(verbatim: "\(page + 1) / \(urls.count)"))
                    }
                }
            }
        }
        .contentShape(.rect)
    }
}
