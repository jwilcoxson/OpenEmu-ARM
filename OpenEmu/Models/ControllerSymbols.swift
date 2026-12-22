import OpenEmuSystem

/// The SF Symbols for what is printed on a controller's buttons. They go beside the button's name, never
/// in its place, and buttons without a symbol just have their name.
enum ControllerSymbols {
    
    private static let symbols: [String: String] = {
        var symbols = [
            "ButtonA": "a.circle", "ButtonB": "b.circle", "ButtonX": "x.circle", "ButtonY": "y.circle",
            "ButtonCross": "xmark.circle", "ButtonCircle": "circle.circle",
            "ButtonSquare": "square.circle", "ButtonTriangle": "triangle.circle",
            "ButtonPlus": "plus.circle", "ButtonMinus": "minus.circle", "ButtonHome": "house.circle",
        ]
        for direction in ["Up", "Down", "Left", "Right"] {
            symbols["DPad\(direction)"] = "dpad.\(direction.lowercased()).filled"
            symbols["LeftAnalog\(direction)"] = "l.joystick.tilt.\(direction.lowercased())"
            symbols["RightAnalog\(direction)"] = "r.joystick.tilt.\(direction.lowercased())"
        }
        for (side, name) in [("L", "Left"), ("R", "Right")] {
            let letter = side.lowercased()
            symbols["Button\(side)1"] = "\(letter)1.button.roundedbottom.horizontal"
            symbols["Button\(side)2"] = "\(letter)2.button.roundedtop.horizontal"
            symbols["Button\(side)2Button"] = "\(letter)2.button.roundedtop.horizontal"
            symbols["Button\(side)3"] = "\(letter).joystick.press.down"
            symbols["Button\(name)Analog"] = "\(letter).joystick.press.down"
            symbols["Button\(name)Shoulder"] = "\(letter)b.button.roundedbottom.horizontal"
            symbols["Button\(name)Trigger"] = "\(letter)t.button.roundedtop.horizontal"
            symbols["Button\(side)"] = "\(letter).button.roundedbottom.horizontal"
            symbols["ButtonZ\(side)"] = "z\(letter).button.roundedtop.horizontal"
        }
        return symbols
    }()
    
    static var all: [String] { Array(symbols.values) }
    
    /// Control identifiers start with the identifier of the controller.
    static func symbol(forControl identifier: String, ofController controller: String) -> String? {
        guard identifier.hasPrefix(controller) else { return nil }
        return symbols[String(identifier.dropFirst(controller.count))]
    }
    
    /// The symbols of a controller's buttons, by the names the bindings show.
    static func symbolsByName(for controller: OEControllerDescription) -> [String: String] {
        var result: [String: String] = [:]
        for value in controller.controls.flatMap({ $0.controlValues ?? [] }) {
            result[value.name] = symbol(forControl: value.identifier, ofController: controller.identifier)
        }
        return result
    }
}

/// A controller's battery, for controllers that say how it is doing.
struct ControllerBattery: Equatable {
    
    let symbol: String
    let text: String
    
    init?(state: OEDeviceBatteryState, level: Double) {
        guard state != .unreported else { return nil }
        let level = min(max(level, 0), 1)
        let percentage = level.formatted(.percent.precision(.fractionLength(0)))
        if state == .discharging {
            symbol = "battery.\(Int((level * 4).rounded()) * 25)percent"
            text = percentage
        } else {
            symbol = "battery.100percent.bolt"
            text = state == .full
                ? NSLocalizedString("Charged", comment: "Controller battery")
                : String(format: NSLocalizedString("%@, charging", comment: "Controller battery"), percentage)
        }
    }
}
