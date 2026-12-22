import SwiftUI

/// The small icons over the game for quick saves, screenshots, rewinding and the like.
@Observable
final class GameNotificationModel {
    
    static let showsNotificationsKey = "OEShowNotifications"
    
    enum Icon: String {
        case quickSave = "square.and.arrow.down"
        case screenshot = "camera.fill"
        case fastForward = "forward.fill"
        case rewind = "backward.fill"
        case stepForward = "forward.frame.fill"
        case stepBackward = "backward.frame.fill"
        case lowBattery = "battery.25percent"
        
        var announcement: String {
            if self == .lowBattery { return NSLocalizedString("Low Controller Battery", comment: "Device battery level is low.") }
            let key = switch self {
            case .quickSave: "Quick Save"
            case .screenshot: "Screenshot"
            case .fastForward: "Fast Forward"
            case .rewind: "Rewind"
            case .stepForward: "Step Forward"
            case .stepBackward: "Step Backward"
            case .lowBattery: ""
            }
            return localized(key, in: .controlLabels)
        }
    }
    
    private var flashing: Icon?
    private var isFastForwarding = false
    private var isRewinding = false
    @ObservationIgnored private var flashEnd: Task<Void, Never>?
    
    /// Fast forwarding while rewinding is a fast rewind.
    var icon: Icon? { flashing ?? (isRewinding ? .rewind : isFastForwarding ? .fastForward : nil) }
    
    private var isEnabled: Bool { UserDefaults.standard.bool(forKey: Self.showsNotificationsKey) }
    
    /// Shows an icon for a moment.
    func flash(_ icon: Icon) {
        announce(icon)
        guard isEnabled else { return }
        flashing = icon
        flashEnd?.cancel()
        flashEnd = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(icon == .lowBattery ? 5 : 1.5))
            if !Task.isCancelled { self?.flashing = nil }
        }
    }
    
    func setFastForwarding(_ isActive: Bool) {
        guard isActive != isFastForwarding else { return }
        isFastForwarding = isActive
        if isActive { announce(.fastForward) }
    }
    
    func setRewinding(_ isActive: Bool) {
        guard isActive != isRewinding else { return }
        isRewinding = isActive
        if isActive { announce(.rewind) }
    }
    
    var visibleIcon: Icon? { isEnabled ? icon : nil }
    
    private func announce(_ icon: Icon) {
        NSAccessibility.post(element: NSApp.mainWindow as Any, notification: .announcementRequested, userInfo: [
            .announcement: icon.announcement, .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }
}

private struct GameNotificationView: View {
    
    let model: GameNotificationModel
    
    var body: some View {
        ZStack {
            if let icon = model.visibleIcon {
                Image(systemName: icon.rawValue)
                    .font(.system(size: 18))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.6), radius: 2)
                    .id(icon)
                    .transition(.opacity)
            }
        }
        .frame(width: 28, height: 28)
        .animation(.easeInOut(duration: 0.25), value: model.visibleIcon)
        .accessibilityHidden(true)
    }
}

/// Lets clicks through to the game.
final class GameNotificationHost: NSView {
    
    init(model: GameNotificationModel) {
        super.init(frame: NSRect(x: 0, y: 0, width: 28, height: 28))
        let host = NSHostingView(rootView: GameNotificationView(model: model))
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
    
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
