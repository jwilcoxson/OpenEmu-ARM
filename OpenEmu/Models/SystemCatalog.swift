import Foundation

/// Who made a system and when it first came out, anywhere in the world. The system plug-ins don't say.
struct SystemInfo {
    
    let manufacturer: String
    /// Year and month, such as 198307.
    let released: Int
    
    static func info(for systemIdentifier: String) -> SystemInfo? {
        catalog[systemIdentifier.replacingOccurrences(of: "openemu.system.", with: "")]
    }
    
    private static let catalog: [String: SystemInfo] = {
        let systems: [String: [String: Int]] = [
            "Atari": ["2600": 197709, "5200": 198211, "7800": 198605, "lynx": 198909, "jaguar": 199311],
            "Bandai": ["ws": 199903],
            "Coleco": ["colecovision": 198208],
            "Commodore": ["c64": 198208],
            "Magnavox": ["odyssey2": 197812],
            "Mattel": ["intellivision": 197912],
            "Microsoft": ["xbox": 200111],
            "NEC": ["pce": 198710, "pcecd": 198812, "pcfx": 199412],
            "Nintendo": [
                "nes": 198307, "fds": 198602, "gb": 198904, "snes": 199011, "vb": 199507, "n64": 199606,
                "gba": 200103, "gc": 200109, "pokemonmini": 200111, "nds": 200411, "wii": 200611,
            ],
            "Sega": [
                "sg1000": 198307, "sms": 198510, "sg": 198810, "gg": 199010, "scd": 199112,
                "32x": 199411, "saturn": 199411, "dc": 199811,
            ],
            "SNK": ["ngp": 199810],
            "Sony": ["psx": 199412, "ps2": 200003, "psp": 200412],
            "The 3DO Company": ["3do": 199310],
            "Vectrex": ["vectrex": 198211],
            "Watara": ["sv": 199206],
        ]
        return systems.reduce(into: [:]) { catalog, entry in
            for (id, released) in entry.value { catalog[id] = SystemInfo(manufacturer: entry.key, released: released) }
        }
    }()
    
    /// Groups systems by manufacturer, alphabetically, with the oldest first in each group. Systems
    /// that aren't in the catalog come last.
    static func group<System>(_ systems: [System], identifier: (System) -> String, name: (System) -> String) -> [(manufacturer: String?, systems: [System])] {
        Dictionary(grouping: systems) { info(for: identifier($0))?.manufacturer }
            .map { manufacturer, systems in
                (manufacturer, systems.sorted {
                    let (a, b) = (info(for: identifier($0))?.released ?? 0, info(for: identifier($1))?.released ?? 0)
                    return a != b ? a < b : name($0).localizedStandardCompare(name($1)) == .orderedAscending
                })
            }
            .sorted {
                guard let a = $0.0 else { return false }
                guard let b = $1.0 else { return true }
                return a.localizedStandardCompare(b) == .orderedAscending
            }
    }
}
