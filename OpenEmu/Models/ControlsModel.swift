import AppKit
import OpenEmuKit
import OpenEmuSystem

/// The Controls settings: which system, player and input device is being set up, and what each of
/// the system's buttons is assigned to.
@Observable
final class ControlsModel {
    
    static let selectionRollsOverKey = "ButtonHighlightRollsOver"
    
    private enum DefaultsKey {
        static let system = "lastControlsPlugin"
        static let player = "lastControlsPlayer"
        static let usesKeyboard = "OEKeyboardBindingsIsSelectedKey"
    }
    
    struct System: Identifiable, Hashable {
        let id: String
        let name: String
    }
    
    enum Input: Hashable {
        case keyboard
        case device(OEDeviceHandler)
    }
    
    struct Section: Identifiable {
        let id: Int
        let title: String
        var rows: [Row] = []
    }
    
    struct Row: Identifiable {
        
        enum Content {
            case key(name: String, label: String)
            case headline(String)
            case separator
        }
        
        let id: Int
        let content: Content
    }
    
    private(set) var systems: [System] = []
    private(set) var systemID: String?
    private(set) var sections: [Section] = []
    private(set) var playerCount = 1
    private(set) var player = 1
    private(set) var devices: [OEDeviceHandler] = []
    private(set) var input = Input.keyboard
    /// What each key is assigned to, as shown to the user.
    private(set) var assignments: [String: String] = [:]
    
    /// SF Symbols for the assignments that have one.
    private(set) var assignmentSymbols: [String: String] = [:]
    
    private(set) var battery: ControllerBattery?
    private(set) var supportsRumble = false
    private(set) var rumbleIntensity = 1.0
    
    /// The key that takes the next input.
    private(set) var selectedKey: String?
    
    @ObservationIgnored var selectionDidChange: () -> Void = {}
    @ObservationIgnored private var bindings: OESystemBindings?
    @ObservationIgnored private var orderedKeys: [String] = []
    @ObservationIgnored private var readingEvent: OEHIDEvent?
    @ObservationIgnored private var ignoredEvents = Set<IgnoredEvent>()
    @ObservationIgnored private var rumbleTest: Task<Void, Never>?
    @ObservationIgnored private let tokens = NotificationTokens()
    
    init() {
        let defaults = UserDefaults.standard
        reloadSystems()
        reloadDevices()
        let saved = defaults.string(forKey: DefaultsKey.system)
        if let system = systems.first(where: { $0.id == saved }) ?? systems.first { selectSystem(system.id) }
        
        tokens.observe(.OEDBSystemAvailabilityDidChange) { [weak self] _ in self?.reloadSystems() }
        for name in [Notification.Name.OEDeviceManagerDidAddDeviceHandler, .OEDeviceManagerDidRemoveDeviceHandler] {
            tokens.observe(name, object: OEDeviceManager.shared) { [weak self] _ in
                self?.reloadDevices()
                self?.updateInput()
            }
        }
        tokens.observe(.OEDeviceHandlerStatusDidChange) { [weak self] _ in self?.updateDeviceStatus() }
    }
    
    // MARK: - Systems and Players
    
    private func reloadSystems() {
        guard let context = OELibraryDatabase.default?.mainThreadContext else { return }
        systems = OEDBSystem.enabledSystems(in: context).compactMap(\.plugin).map {
            System(id: $0.systemIdentifier, name: $0.systemName)
        }
        if let systemID, !systems.contains(where: { $0.id == systemID }), let first = systems.first {
            selectSystem(first.id)
        }
    }
    
    func selectSystem(_ id: String) {
        guard id != systemID, let controller = OESystemPlugin.systemPlugin(forIdentifier: id)?.controller else { return }
        select(nil)
        systemID = id
        bindings = OEBindingsController.default.systemBindings(for: controller)
        UserDefaults.standard.set(id, forKey: DefaultsKey.system)
        
        (sections, orderedKeys) = Self.parse(controller.controlPageList)
        playerCount = max(1, Int(controller.numberOfPlayers))
        let saved = UserDefaults.standard.integer(forKey: DefaultsKey.player)
        player = (1...playerCount).contains(saved) ? saved : 1
        updateInput()
    }
    
    func selectPlayer(_ player: Int) {
        self.player = player
        UserDefaults.standard.set(player, forKey: DefaultsKey.player)
        updateInput()
    }
    
    /// The list alternates between section titles and their groups of rows.
    private static func parse(_ pages: [Any]?) -> ([Section], [String]) {
        var sections: [Section] = []
        var keys: [String] = []
        var rowID = 0
        for page in pages ?? [] {
            if let title = page as? String {
                sections.append(Section(id: sections.count, title: localized(title, in: .controlLabels)))
            } else if let groups = page as? [[Any]], !sections.isEmpty {
                for row in groups.joined() {
                    let content: Row.Content
                    if let text = row as? String {
                        content = text == "-" ? .separator : .headline(localized(text, in: .controlLabels))
                    } else if let key = row as? [String: String], let name = key[OEControlListKeyNameKey] {
                        content = .key(name: name, label: localized(key[OEControlListKeyLabelKey] ?? "", in: .controlLabels))
                        keys.append(name)
                    } else {
                        continue
                    }
                    sections[sections.count - 1].rows.append(Row(id: rowID, content: content))
                    rowID += 1
                }
            }
        }
        return (sections, keys)
    }
    
    // MARK: - Input Devices
    
    private var currentDevice: OEDeviceHandler? {
        bindings?.devicePlayerBindings(forPlayer: UInt(player))?.deviceHandler
    }
    
    private var playerBindings: OEPlayerBindings? {
        input == .keyboard ? bindings?.keyboardPlayerBindings(forPlayer: UInt(player)) : bindings?.devicePlayerBindings(forPlayer: UInt(player))
    }
    
    private func reloadDevices() {
        devices = OEDeviceManager.shared.controllerDeviceHandlers.sorted {
            Self.name(of: $0).localizedStandardCompare(Self.name(of: $1)) == .orderedAscending
        }
    }
    
    static func name(of device: OEDeviceHandler) -> String { device.deviceDescription?.name ?? "" }
    
    /// Names the player as well, because it is all that tells identical controllers apart.
    func title(of device: OEDeviceHandler) -> String {
        guard let number = bindings?.player(for: device), number > 0 else { return Self.name(of: device) }
        let player = String(format: NSLocalizedString("Player %ld", comment: ""), Int(number))
        return "\(Self.name(of: device)) (\(player))"
    }
    
    /// Shows the device the player last used, or the keyboard if they have none.
    private func updateInput() {
        let device = currentDevice
        if device == nil { UserDefaults.standard.set(true, forKey: DefaultsKey.usesKeyboard) }
        input = if let device, !UserDefaults.standard.bool(forKey: DefaultsKey.usesKeyboard) { .device(device) } else { .keyboard }
        updateAssignments()
        updateDeviceStatus()
    }
    
    private func updateDeviceStatus() {
        rumbleIntensity = RumbleIntensity.value(forPlayer: UInt(player))
        if case .device(let device) = input {
            battery = ControllerBattery(state: device.batteryState, level: device.batteryLevel)
            supportsRumble = device.supportsRumble
        } else {
            battery = nil
            supportsRumble = false
        }
    }
    
    func setRumbleIntensity(_ intensity: Double) {
        RumbleIntensity.set(intensity, forPlayer: UInt(player))
        rumbleIntensity = intensity
    }
    
    /// Runs the motors for a moment, as strong as a game would at most.
    func testRumble() {
        guard case .device(let device) = input else { return }
        let intensity = rumbleIntensity
        let previousTest = rumbleTest
        previousTest?.cancel()
        rumbleTest = Task { @MainActor in
            // The last test may be on another controller, which it has to stop first.
            await previousTest?.value
            guard !Task.isCancelled else { return }
            device.rumble(withStrongIntensity: intensity, weakIntensity: intensity)
            try? await Task.sleep(for: .seconds(0.6))
            device.rumble(withStrongIntensity: 0, weakIntensity: 0)
        }
    }
    
    func stopRumbleTest() { rumbleTest?.cancel() }
    
    func selectInput(_ input: Input) {
        UserDefaults.standard.set(input == .keyboard, forKey: DefaultsKey.usesKeyboard)
        if case .device(let device) = input, device != currentDevice {
            bindings?.setDeviceHandler(device, forPlayer: UInt(player))
        }
        updateInput()
    }
    
    private func updateAssignments() {
        let playerBindings = playerBindings
        assignments = Dictionary(orderedKeys.map { ($0, playerBindings?.value(forKey: $0) as? String ?? "") }, uniquingKeysWith: { first, _ in first })
        if case .device(let device) = input, let controller = device.controllerDescription {
            let symbols = ControllerSymbols.symbolsByName(for: controller)
            assignmentSymbols = assignments.compactMapValues { symbols[$0] }
        } else {
            assignmentSymbols = [:]
        }
    }
    
    // MARK: - Selection
    
    /// Selects a key, or deselects it if it already is.
    func toggle(_ key: String?) {
        select(key == selectedKey ? nil : key)
    }
    
    func select(_ key: String?) {
        guard key != selectedKey else { return }
        selectedKey = key
        selectionDidChange()
    }
    
    private func selectKey(after keys: [String]) {
        guard let index = orderedKeys.lastIndex(where: keys.contains) else { return select(nil) }
        if index + 1 < orderedKeys.count {
            select(orderedKeys[index + 1])
        } else {
            let rollsOver = UserDefaults.standard.bool(forKey: Self.selectionRollsOverKey) && orderedKeys.count > 1
            select(rollsOver ? orderedKeys[0] : nil)
        }
    }
    
    func clearSelectedKey() {
        guard let selectedKey else { return }
        playerBindings?.removeEventForKey(withName: selectedKey)
        updateAssignments()
    }
    
    // MARK: - Assigning
    
    func handle(_ event: OEHIDEvent) {
        guard shouldRegister(event), !event.hasOffState, let selectedKey else { return }
        
        let isKeyboard = event.type == .keyboard
        UserDefaults.standard.set(isKeyboard, forKey: DefaultsKey.usesKeyboard)
        if !isKeyboard, let number = bindings?.playerNumber(for: event), number > 0, number != player {
            player = Int(number)
            UserDefaults.standard.set(player, forKey: DefaultsKey.player)
        }
        updateInput()
        let assigned = playerBindings?.assign(event, toKeyWithName: selectedKey)
        updateAssignments()
        
        // Moving on by itself confuses VoiceOver.
        if NSWorkspace.shared.isVoiceOverEnabled {
            select(nil)
        } else {
            selectKey(after: (assigned as? OEKeyBindingGroupDescription)?.keyNames ?? [selectedKey])
        }
    }
    
    /// Reads one input at a time: anything else that is pressed is ignored until it is released.
    private func shouldRegister(_ event: OEHIDEvent) -> Bool {
        if let readingEvent, readingEvent.isUsageEqual(to: event) {
            if event.hasOffState { self.readingEvent = nil }
            return false
        }
        if ignoredEvents.contains(IgnoredEvent(event)) {
            if event.hasOffState { ignoredEvents.remove(IgnoredEvent(event)) }
            return false
        }
        // Escape clears a key, which is handled as a key press.
        guard !event.isEscapeKeyEvent else { return false }
        // The keyboard only counts once chosen: https://github.com/OpenEmu/OpenEmu/issues/403
        guard event.type != .keyboard || input == .keyboard else { return false }
        guard !event.hasOffState else { return false }
        guard readingEvent == nil else {
            ignoredEvents.insert(IgnoredEvent(event))
            return false
        }
        readingEvent = event
        return true
    }
}

/// Compares events by what was pressed rather than by its state.
private struct IgnoredEvent: Hashable {
    
    let event: OEHIDEvent
    
    init(_ event: OEHIDEvent) {
        self.event = event
    }
    
    static func == (a: IgnoredEvent, b: IgnoredEvent) -> Bool { a.event.isUsageEqual(to: b.event) }
    func hash(into hasher: inout Hasher) { hasher.combine(event.controlIdentifier) }
}
