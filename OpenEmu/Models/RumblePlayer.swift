import OpenEmuSystem

/// What rumble needs from a controller.
protocol RumbleDevice: AnyObject {
    var supportsRumble: Bool { get }
    func rumble(withStrongIntensity strongIntensity: CGFloat, weakIntensity: CGFloat)
}

extension OEDeviceHandler: RumbleDevice {}

/// How strong each player wants their controller to vibrate, from 0 to 1.
enum RumbleIntensity {
    
    private static func key(_ player: UInt) -> String { "OERumbleIntensityPlayer\(player)" }
    
    static func value(forPlayer player: UInt, in defaults: UserDefaults = .standard) -> Double {
        let value = defaults.object(forKey: key(player)) as? Double ?? 1
        return min(max(value, 0), 1)
    }
    
    static func set(_ value: Double, forPlayer player: UInt, in defaults: UserDefaults = .standard) {
        defaults.set(value, forKey: key(player))
    }
}

/// Plays a game's rumble on the controllers of its players. Motors run until they are told to stop, so
/// everything that takes a controller away from the game has to go through here.
final class RumblePlayer {
    
    private struct Level {
        let strong: Double, weak: Double
        var isOff: Bool { strong <= 0 && weak <= 0 }
    }
    
    /// Whether the game is running and has the controllers. The motors rest while it doesn't.
    var isEnabled = false {
        didSet { if isEnabled != oldValue { update() } }
    }
    
    private var levels: [UInt: Level] = [:]
    private var running: [UInt: RumbleDevice] = [:]
    private let device: (UInt) -> RumbleDevice?
    private let intensity: (UInt) -> Double
    
    init(device: @escaping (UInt) -> RumbleDevice?, intensity: @escaping (UInt) -> Double = { RumbleIntensity.value(forPlayer: $0) }) {
        self.device = device
        self.intensity = intensity
    }
    
    func set(strong: Float, weak: Float, forPlayer player: UInt) {
        let level = Level(strong: Double(strong), weak: Double(weak))
        levels[player] = level.isOff ? nil : level
        update(player)
    }
    
    /// Forgets what the game last asked for, because it is gone.
    func stop() {
        levels = [:]
        update()
    }
    
    /// Call after players may have changed controllers.
    func devicesDidChange() {
        if !levels.isEmpty || !running.isEmpty { update() }
    }
    
    private func update() {
        let players = Set(levels.keys).union(running.keys)
        // Stop first: a controller may have moved to another player.
        for player in players where running[player] !== target(for: player) { stopDevice(of: player) }
        for player in players { update(player) }
    }
    
    private func target(for player: UInt) -> RumbleDevice? {
        guard isEnabled, levels[player] != nil, let device = device(player), device.supportsRumble else { return nil }
        return device
    }
    
    private func update(_ player: UInt) {
        let target = target(for: player)
        if running[player] !== target { stopDevice(of: player) }
        guard let target, let level = levels[player] else { return }
        let intensity = intensity(player)
        target.rumble(withStrongIntensity: level.strong * intensity, weakIntensity: level.weak * intensity)
        running[player] = target
    }
    
    private func stopDevice(of player: UInt) {
        running.removeValue(forKey: player)?.rumble(withStrongIntensity: 0, weakIntensity: 0)
    }
}
