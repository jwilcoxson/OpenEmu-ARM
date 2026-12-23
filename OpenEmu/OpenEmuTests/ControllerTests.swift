import XCTest
import AppKit
import GameController
import OpenEmuSystem
@testable import OpenEmu

final class ControllerMatcherTests: XCTestCase {
    
    private let matcher = OEGameControllerMatcher()
    private let deviceA = NSObject(), deviceB = NSObject(), controllerA = NSObject(), controllerB = NSObject()
    
    private func addIdenticalPads() {
        for device in [deviceA, deviceB] { matcher.addDevice(device, family: .dualSense) }
        for controller in [controllerA, controllerB] { matcher.addController(controller, family: .dualSense) }
        matcher.pairUniqueDevices()
    }
    
    func testPairsDifferentControllersByFamily() {
        matcher.addDevice(deviceA, family: .xbox)
        matcher.addDevice(deviceB, family: .switchPro)
        matcher.addController(controllerB, family: .switchPro)
        matcher.addController(controllerA, family: .xbox)
        matcher.pairUniqueDevices()
        XCTAssertIdentical(matcher.controller(forDevice: deviceA) as AnyObject, controllerA)
        XCTAssertIdentical(matcher.controller(forDevice: deviceB) as AnyObject, controllerB)
    }
    
    func testNeverPairsAcrossFamilies() {
        matcher.addDevice(deviceA, family: .xbox)
        matcher.addController(controllerA, family: .dualSense)
        matcher.pairUniqueDevices()
        XCTAssertNil(matcher.controller(forDevice: deviceA))
    }
    
    func testIdenticalControllersWaitForAPress() {
        addIdenticalPads()
        XCTAssertEqual(matcher.numberOfPairs, 0)
        
        XCTAssertTrue(matcher.notePress(deviceA))
        XCTAssertTrue(matcher.notePress(controllerB))
        matcher.resolvePresses()
        XCTAssertIdentical(matcher.controller(forDevice: deviceA) as AnyObject, controllerB)
        XCTAssertNil(matcher.controller(forDevice: deviceB))
        XCTAssertFalse(matcher.notePress(deviceA))
        
        // The other two are the only ones left.
        matcher.pairUniqueDevices()
        XCTAssertIdentical(matcher.controller(forDevice: deviceB) as AnyObject, controllerA)
    }
    
    func testSimultaneousPressesDecideNothing() {
        addIdenticalPads()
        for press in [deviceA, controllerA, deviceB, controllerB] { matcher.notePress(press) }
        matcher.resolvePresses()
        XCTAssertEqual(matcher.numberOfPairs, 0)
        
        // Nor does half a press, later completed by another controller's.
        matcher.notePress(deviceA)
        matcher.resolvePresses()
        matcher.notePress(controllerB)
        matcher.resolvePresses()
        XCTAssertEqual(matcher.numberOfPairs, 0)
    }
    
    func testReconnect() {
        matcher.addDevice(deviceA, family: .xbox)
        matcher.addController(controllerA, family: .xbox)
        matcher.pairUniqueDevices()
        matcher.remove(controllerA)
        XCTAssertNil(matcher.controller(forDevice: deviceA))
        matcher.addController(controllerB, family: .xbox)
        matcher.pairUniqueDevices()
        XCTAssertIdentical(matcher.controller(forDevice: deviceA) as AnyObject, controllerB)
    }
}

final class ControllerStatusTests: XCTestCase {
    
    func testWarnsOncePerDischarge() {
        let warning = OEBatteryWarning()
        XCTAssertFalse(warning.shouldWarn(for: .unreported, level: 0.05))
        XCTAssertFalse(warning.shouldWarn(for: .discharging, level: 0), "0 means it isn't known yet")
        XCTAssertFalse(warning.shouldWarn(for: .discharging, level: 0.5))
        XCTAssertTrue(warning.shouldWarn(for: .discharging, level: 0.15))
        XCTAssertFalse(warning.shouldWarn(for: .discharging, level: 0.1))
        XCTAssertFalse(warning.shouldWarn(for: .charging, level: 0.1))
        XCTAssertTrue(warning.shouldWarn(for: .discharging, level: 0.1))
    }
    
    func testRumbleLocalities() {
        var strong: NSString = "", weak: NSString = ""
        func localities(_ supported: Set<GCHapticsLocality>) -> [String] {
            withUnsafeMutablePointer(to: &strong) { strong in
                withUnsafeMutablePointer(to: &weak) { weak in
                    OEGameControllerRumbleLocalities(supported, AutoreleasingUnsafeMutablePointer(strong), AutoreleasingUnsafeMutablePointer(weak))
                }
            }
            return [strong as String, weak as String]
        }
        XCTAssertEqual(localities([.default, .leftHandle, .rightHandle]), [GCHapticsLocality.leftHandle.rawValue, GCHapticsLocality.rightHandle.rawValue])
        XCTAssertEqual(localities([.default, .leftHandle]), [GCHapticsLocality.default.rawValue, GCHapticsLocality.default.rawValue])
    }
    
    func testBatteryIsOnlyShownWhenReported() {
        XCTAssertNil(ControllerBattery(state: .unreported, level: 1))
        XCTAssertEqual(ControllerBattery(state: .discharging, level: 0.52)?.symbol, "battery.50percent")
        XCTAssertEqual(ControllerBattery(state: .charging, level: 0.5)?.symbol, "battery.100percent.bolt")
    }
    
    func testSymbolsExist() {
        XCTAssertNil(NSImage(systemSymbolName: "openemu.no.such.symbol", accessibilityDescription: nil))
        let batteries = [0, 0.25, 0.5, 0.75, 1].compactMap { ControllerBattery(state: .discharging, level: $0)?.symbol }
        for symbol in ControllerSymbols.all + batteries + ["battery.100percent.bolt", GameNotificationModel.Icon.lowBattery.rawValue] {
            XCTAssertNotNil(NSImage(systemSymbolName: symbol, accessibilityDescription: nil), symbol)
        }
    }
    
    func testSymbolsFollowTheController() {
        XCTAssertEqual(ControllerSymbols.symbol(forControl: "OEPadButtonA", ofController: "OEPad"), "a.circle")
        XCTAssertNil(ControllerSymbols.symbol(forControl: "OEPadButton17", ofController: "OEPad"))
        XCTAssertNil(ControllerSymbols.symbol(forControl: "OEOtherButtonA", ofController: "OEPad"))
    }
}

final class ControllerEventTests: XCTestCase {
    
    func testAnalogValuesSurviveTheTripToTheGame() throws {
        let gameController = OEGameController(controller: .withExtendedGamepad())
        let handler = try XCTUnwrap(OEGameControllerDeviceHandler(gameController: gameController))
        let events: [OEHIDEvent] = [
            .axisEvent(with: handler, timestamp: 1, axis: .X, value: -0.4, cookie: 1),
            .triggerEvent(with: handler, timestamp: 1, axis: .rx, value: 0.6, cookie: 2),
        ]
        for event in events {
            let data = try NSKeyedArchiver.archivedData(withRootObject: event, requiringSecureCoding: true)
            let copy = try XCTUnwrap(NSKeyedUnarchiver.unarchivedObject(ofClass: OEHIDEvent.self, from: data))
            XCTAssertEqual(copy.value, event.value, accuracy: 0.001)
            XCTAssertEqual(copy.direction, event.direction)
        }
        XCTAssertEqual(events[1].direction, .positive)
    }
}

final class GameControllerInputTests: XCTestCase {
    
    private var events: [OEHIDEvent] = []
    private var monitor: Any?
    
    override func setUp() {
        monitor = OEDeviceManager.shared.addGlobalEventMonitorHandler { [unowned self] _, event in
            events.append(event)
            return false
        }
    }
    
    override func tearDown() {
        OEDeviceManager.shared.removeMonitor(monitor!)
    }
    
    /// A controller of a family that isn't attached. Its inputs are set with the snapshot.
    private func pad(_ family: OEGameControllerFamily) throws -> (GCExtendedGamepad, OEGameControllerDeviceHandler) {
        let controller = GCController.withExtendedGamepad()
        let gameController = OEGameController(controller: controller)
        gameController.setValue(family.rawValue, forKey: "family")
        let handler = try XCTUnwrap(OEGameControllerDeviceHandler(gameController: gameController))
        return (try XCTUnwrap(controller.extendedGamepad), handler)
    }
    
    private func name(of event: OEHIDEvent, on handler: OEDeviceHandler) -> String? {
        handler.controllerDescription?.controlValueDescription(for: event).identifier
    }
    
    func testEveryFamilyHasAllItsControls() throws {
        // Two sticks with two axes, the D-pad, and at least 14 buttons and triggers.
        for family in [OEGameControllerFamily.dualShock4, .dualSense, .xbox, .switchPro, .other] {
            let (_, handler) = try pad(family)
            XCTAssertGreaterThanOrEqual(handler.controllerDescription?.numberOfControls ?? 0, 17, "\(family.rawValue)")
        }
    }
    
    func testOneEventPerPress() throws {
        let (gamepad, handler) = try pad(.dualSense)
        handler.updateControls()
        XCTAssertEqual(events.count, 0, "nothing is pressed")
        
        gamepad.buttonA.setValue(1)
        handler.updateControls()
        handler.updateControls()
        XCTAssertEqual(events.map(\.state), [.on])
        XCTAssertEqual(name(of: events[0], on: handler), "OEControllerSonyPS5DualSenseButtonCross")
        
        gamepad.buttonA.setValue(0)
        handler.updateControls()
        XCTAssertEqual(events.map(\.state), [.on, .off])
    }
    
    func testAnalogRangeAndDirection() throws {
        let (gamepad, handler) = try pad(.dualSense)
        gamepad.leftThumbstick.setValueForXAxis(0, yAxis: 1)
        handler.updateControls()
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events[0].value, -1, accuracy: 0.001)
        XCTAssertEqual(name(of: events[0], on: handler), "OEControllerSonyPS5DualSenseLeftAnalogUp")
        
        // Going to the other side passes the middle.
        gamepad.leftThumbstick.setValueForXAxis(0, yAxis: -0.5)
        handler.updateControls()
        XCTAssertEqual(events.map(\.direction.rawValue), [-1, 0, 1])
        XCTAssertEqual(events[2].value, 0.5, accuracy: 0.001)
        
        gamepad.leftThumbstick.setValueForXAxis(0.05, yAxis: 0)
        handler.updateControls()
        XCTAssertEqual(events.count, 4, "the dead zone counts as the middle")
        XCTAssertEqual(events[3].direction, .null)
    }
    
    func testDiagonalAndDisconnect() throws {
        let (gamepad, handler) = try pad(.xbox)
        gamepad.dpad.setValueForXAxis(1, yAxis: 1)
        gamepad.rightTrigger.setValue(1)
        handler.updateControls()
        XCTAssertEqual(Set(events.map(\.type)), [.hatSwitch, .trigger])
        XCTAssertEqual(events.first { $0.type == .hatSwitch }?.hatDirection, .northEast)
        
        events = []
        handler.releaseAllControls()
        XCTAssertEqual(events.count, 2)
        XCTAssertTrue(events.allSatisfy(\.hasOffState), "nothing stays pressed")
    }
    
    func testOnlyTheAppDeliversTheseEvents() throws {
        let (gamepad, handler) = try pad(.other)
        gamepad.buttonB.setValue(1)
        handler.updateControls()
        let event = try XCTUnwrap(events.first)
        XCTAssertTrue(event.isDeliveredByApp)
        XCTAssertFalse(OEHIDEvent.buttonEvent(with: OEDeviceHandler(deviceDescription: nil), timestamp: 0, buttonNumber: 1, state: .on, cookie: 1).isDeliveredByApp)
        
        // The game's process has to find the same player for it.
        let data = try NSKeyedArchiver.archivedData(withRootObject: event, requiringSecureCoding: true)
        let copy = try XCTUnwrap(NSKeyedUnarchiver.unarchivedObject(ofClass: OEHIDEvent.self, from: data))
        XCTAssertEqual(copy.deviceHandler?.uniqueIdentifier, handler.uniqueIdentifier)
        XCTAssertEqual(copy.deviceHandler?.isPlaceholder, false)
        XCTAssertTrue(copy.isDeliveredByApp)
    }
}

final class RumblePlayerTests: XCTestCase {
    
    private final class Pad: RumbleDevice {
        var supportsRumble = true
        var level: [Double] = [0, 0]
        func rumble(withStrongIntensity strongIntensity: CGFloat, weakIntensity: CGFloat) { level = [strongIntensity, weakIntensity] }
    }
    
    private let one = Pad(), two = Pad()
    private var devices: [UInt: Pad] = [:]
    private var intensities: [UInt: Double] = [:]
    private lazy var player = RumblePlayer(device: { [unowned self] in devices[$0] }, intensity: { [unowned self] in intensities[$0] ?? 1 })
    
    override func setUp() {
        devices = [1: one, 2: two]
        player.isEnabled = true
    }
    
    func testRoutesPlayerMotorAndIntensity() {
        intensities[2] = 0.5
        player.set(strong: 1, weak: 0, forPlayer: 1)
        player.set(strong: 0, weak: 1, forPlayer: 2)
        XCTAssertEqual(one.level, [1, 0])
        XCTAssertEqual(two.level, [0, 0.5])
        player.set(strong: 0, weak: 0, forPlayer: 1)
        XCTAssertEqual(one.level, [0, 0])
        XCTAssertEqual(two.level, [0, 0.5])
    }
    
    func testRestsWhilePaused() {
        player.set(strong: 1, weak: 1, forPlayer: 1)
        player.isEnabled = false
        XCTAssertEqual(one.level, [0, 0])
        player.set(strong: 0.5, weak: 0, forPlayer: 1)
        XCTAssertEqual(one.level, [0, 0])
        player.isEnabled = true
        XCTAssertEqual(one.level, [0.5, 0])
    }
    
    func testStopsForGood() {
        player.set(strong: 1, weak: 1, forPlayer: 1)
        player.stop()
        XCTAssertEqual(one.level, [0, 0])
        player.isEnabled = false
        player.isEnabled = true
        XCTAssertEqual(one.level, [0, 0])
    }
    
    func testFollowsReassignedControllers() {
        player.set(strong: 1, weak: 0, forPlayer: 1)
        devices = [1: two, 2: one]
        player.devicesDidChange()
        XCTAssertEqual(one.level, [0, 0])
        XCTAssertEqual(two.level, [1, 0])
        
        devices = [:]
        player.devicesDidChange()
        XCTAssertEqual(two.level, [0, 0])
    }
    
    func testSwappingTwoRumblingPlayers() {
        player.set(strong: 1, weak: 0, forPlayer: 1)
        player.set(strong: 0, weak: 1, forPlayer: 2)
        devices = [1: two, 2: one]
        player.devicesDidChange()
        XCTAssertEqual(one.level, [0, 1])
        XCTAssertEqual(two.level, [1, 0])
    }
    
    func testControllersWithoutMotors() {
        one.supportsRumble = false
        player.set(strong: 1, weak: 1, forPlayer: 1)
        XCTAssertEqual(one.level, [0, 0])
    }
    
    func testSavedIntensity() throws {
        let name = "ControllerTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertEqual(RumbleIntensity.value(forPlayer: 1, in: defaults), 1)
        RumbleIntensity.set(0.25, forPlayer: 1, in: defaults)
        XCTAssertEqual(RumbleIntensity.value(forPlayer: 1, in: defaults), 0.25)
        XCTAssertEqual(RumbleIntensity.value(forPlayer: 2, in: defaults), 1)
    }
}
