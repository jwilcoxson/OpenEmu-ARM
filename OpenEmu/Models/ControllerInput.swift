import OpenEmuSystem

/// Where input from controllers comes from. HID works with everything and with all saved bindings, so
/// Game Controller only adds the battery and vibration unless it is chosen in the hidden Debug settings.
enum ControllerInput: String {
    
    case hid = "HID"
    case gameController = "GameController"
    case hidOnly = "HIDOnly"
    
    static let key = "OEControllerInput"
    
    static var current: ControllerInput {
        UserDefaults.standard.string(forKey: key).flatMap(ControllerInput.init) ?? .hid
    }
    
    func start() {
        guard self != .hidOnly else { return }
        OEDeviceManager.shared.startGameControllerSupportOwningInput(self == .gameController)
    }
}
