import SwiftUI

@Observable
final class GameControlsBarModel {
    var isPaused = false
    var isFullScreen = false
    var volume = UserDefaults.standard.float(forKey: OEGameVolumeKey)
}

/// The buttons that float over a running game.
struct GameControlsBarView: View {
    
    /// What the bar's window and game do for it. Menus get the frame of the button that opened them.
    struct Actions {
        var stop: () -> Void
        var togglePause: () -> Void
        var restart: () -> Void
        var showSaveMenu: (CGRect) -> Void
        var showOptionsMenu: (CGRect) -> Void
        var mute: () -> Void
        var unmute: () -> Void
        var setVolume: (Float) -> Void
        var toggleFullScreen: () -> Void
    }
    
    static let size = NSSize(width: 442, height: 42)
    
    let model: GameControlsBarModel
    let actions: Actions
    
    var body: some View {
        HStack(spacing: 0) {
            BarButton("power", help: NSLocalizedString("Quit Game", comment: "HUD bar, tooltip"), action: actions.stop)
            Spacer().frame(width: 14)
            BarButton(model.isPaused ? "play.fill" : "pause.fill",
                      help: model.isPaused ? NSLocalizedString("Resume Game", comment: "HUD bar, tooltip") : NSLocalizedString("Pause Game", comment: "HUD bar, tooltip"),
                      action: actions.togglePause)
            BarButton("arrow.counterclockwise", help: NSLocalizedString("Restart Game", comment: "HUD bar, tooltip"), action: actions.restart)
            Spacer().frame(width: 14)
            BarMenuButton("square.and.arrow.down", help: NSLocalizedString("Create or Load Save State", comment: "HUD bar, tooltip"), action: actions.showSaveMenu)
            BarMenuButton("gearshape.fill", help: NSLocalizedString("Options", comment: "HUD bar, tooltip"), action: actions.showOptionsMenu)
            Spacer()
            BarButton("speaker.fill", help: NSLocalizedString("Mute Audio", comment: "HUD bar, tooltip"), action: actions.mute)
            Slider(value: Binding(get: { model.volume }, set: actions.setVolume), in: 0...1)
                .controlSize(.mini)
                .frame(width: 76)
                .help(NSLocalizedString("Change Volume", comment: "HUD bar, tooltip"))
                .accessibilityLabel(NSLocalizedString("Change Volume", comment: "HUD bar, tooltip"))
            BarButton("speaker.wave.3.fill", help: NSLocalizedString("Unmute Audio", comment: "HUD bar, tooltip"), action: actions.unmute)
            Spacer().frame(width: 14)
            BarButton(model.isFullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                      help: NSLocalizedString("Toggle Fullscreen", comment: "HUD bar, tooltip"), action: actions.toggleFullScreen)
        }
        .padding(.horizontal, 10)
        .frame(width: Self.size.width, height: Self.size.height)
        .background { Color.clear.contentShape(.rect).gesture(WindowDragGesture()) }
        // The bar's window never becomes key, but its controls must not look inactive.
        .environment(\.controlActiveState, .key)
    }
}

private struct BarButton: View {
    
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var isHovering = false
    
    init(_ symbol: String, help: String, action: @escaping () -> Void) {
        self.symbol = symbol
        self.help = help
        self.action = action
    }
    
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .frame(width: 34, height: 30)
                .background(.white.opacity(isHovering ? 0.15 : 0), in: .rect(cornerRadius: 7))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

private struct BarMenuButton: View {
    
    let symbol: String
    let help: String
    let action: (CGRect) -> Void
    @State private var frame = CGRect.zero
    
    init(_ symbol: String, help: String, action: @escaping (CGRect) -> Void) {
        self.symbol = symbol
        self.help = help
        self.action = action
    }
    
    var body: some View {
        BarButton(symbol, help: help) { action(frame) }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
    }
}

/// Takes clicks although its window is never key.
final class GameControlsBarHost: NSHostingView<GameControlsBarView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
