import Foundation

/// A freely distributable game from the homebrew catalogue.
struct HomebrewGame: Identifiable, Equatable {
    
    let id: Int
    let name: String
    let developer: String
    let website: URL?
    let fileURL: URL?
    let fileIndex: Int
    let gameDescription: String
    let released: Date?
    let systemIdentifier: String
    let md5: String
    let images: [URL]
    
    var systemShortName: String {
        systemIdentifier.components(separatedBy: ".").last?.uppercased() ?? ""
    }
}

/// The homebrew catalogue: the featured games, then every other game grouped by system.
struct HomebrewFeed: Equatable {
    
    struct Section: Identifiable, Equatable {
        /// The system identifier.
        let id: String
        var games: [HomebrewGame]
    }
    
    static let url = URL(string: "https://raw.githubusercontent.com/OpenEmu/OpenEmu-Update/master/games.xml")!
    
    private(set) var featured: [HomebrewGame] = []
    private(set) var sections: [Section] = []
    
    /// The first three games come before any `<system>` element and are the featured ones.
    init(xml data: Data) throws {
        let document = try XMLDocument(data: data)
        for (index, node) in try document.nodes(forXPath: "//system | //game").enumerated() {
            if node.name == "system" {
                sections.append(Section(id: Self.string("@id", in: node), games: []))
            } else if sections.isEmpty {
                featured.append(Self.game(from: node, id: index))
            } else {
                sections[sections.count - 1].games.append(Self.game(from: node, id: index))
            }
        }
    }
    
    static func load() async throws -> HomebrewFeed {
        let request = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 60)
        let (data, _) = try await URLSession.shared.data(for: request)
        return try HomebrewFeed(xml: data)
    }
    
    private static func string(_ path: String, in node: XMLNode) -> String {
        (try? node.nodes(forXPath: path).last?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)) ?? ""
    }
    
    private static func game(from node: XMLNode, id: Int) -> HomebrewGame {
        let released = TimeInterval(string("@released", in: node)) ?? 0
        return HomebrewGame(
            id: id,
            name: string("@name", in: node),
            developer: string("@developer", in: node),
            website: URL(string: string("@website", in: node)),
            fileURL: URL(string: string("@file", in: node)),
            fileIndex: Int(string("@fileIndex", in: node)) ?? 0,
            gameDescription: string("description", in: node),
            released: released == 0 ? nil : Date(timeIntervalSince1970: released),
            systemIdentifier: string("@system", in: node),
            md5: string("@md5", in: node),
            images: ((try? node.nodes(forXPath: "images/image")) ?? []).compactMap { URL(string: string("@src", in: $0)) }
        )
    }
}
