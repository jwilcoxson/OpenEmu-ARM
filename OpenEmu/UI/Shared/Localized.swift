import SwiftUI

/// The string tables the nibs used. SwiftUI's `Text("…")` only looks in Localizable.
enum StringTable: String {
    case controls = "OEControls", menu = "MainMenu", debug = "Debug", controlLabels = "ControlLabels"
}

/// Looks a key up in one of the older string tables, falling back to the key itself.
func localized(_ key: String, in table: StringTable = .controls) -> String {
    Bundle.main.preferredLocalizedString(forKey: key, value: nil, table: table.rawValue)
}
