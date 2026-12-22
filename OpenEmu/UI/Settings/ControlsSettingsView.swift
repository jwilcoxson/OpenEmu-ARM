import Carbon.HIToolbox.Events
import OpenEmuKit
import OpenEmuSystem
import SwiftUI

struct ControlsSettingsView: View {
    
    static let size = NSSize(width: 540, height: 548)
    
    let model: ControlsModel
    
    var body: some View {
        VStack(spacing: 0) {
            pickers.padding(16)
            Divider()
            KeyList(model: model)
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }
    
    private var pickers: some View {
        Grid(alignment: .leadingFirstTextBaseline, verticalSpacing: 8) {
            GridRow {
                Text("Console").gridColumnAlignment(.trailing)
                Picker("Console", selection: Binding(get: { model.systemID ?? "" }, set: model.selectSystem)) {
                    ForEach(model.systems) { Text(verbatim: $0.name).tag($0.id) }
                }
            }
            GridRow {
                Text("Player")
                Picker("Player", selection: Binding(get: { model.player }, set: model.selectPlayer)) {
                    ForEach(1...model.playerCount, id: \.self) { player in
                        Text(verbatim: String(format: NSLocalizedString("Player %ld", comment: ""), player)).tag(player)
                    }
                }
            }
            GridRow {
                Text("Input")
                Picker("Input", selection: Binding(get: { model.input }, set: model.selectInput)) {
                    Text(NSLocalizedString("Keyboard", comment: "Keyboard bindings menu item.")).tag(ControlsModel.Input.keyboard)
                    Divider()
                    if model.devices.isEmpty {
                        Text(NSLocalizedString("No available controllers", comment: "Menu item indicating that no controllers is plugged in"))
                            .selectionDisabled()
                    }
                    ForEach(model.devices, id: \.self) { device in
                        Text(verbatim: model.title(of: device)).tag(ControlsModel.Input.device(device))
                    }
                }
            }
            if let battery = model.battery {
                GridRow {
                    Text("Battery")
                    Label { Text(verbatim: battery.text) } icon: { Image(systemName: battery.symbol) }
                        .labelStyle(.titleAndIcon)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text("Battery"))
                        .accessibilityValue(Text(verbatim: battery.text))
                }
            }
            if model.supportsRumble {
                GridRow {
                    Text("Vibration")
                    HStack {
                        Slider(value: Binding(get: { model.rumbleIntensity }, set: model.setRumbleIntensity), in: 0...1) { Text("Vibration") }
                        Button("Test", action: model.testRumble).disabled(model.rumbleIntensity == 0)
                    }
                }
            }
        }
        .labelsHidden()
        .frame(width: 340)
    }
}

private struct KeyList: View {
    
    let model: ControlsModel
    
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8, pinnedViews: .sectionHeaders) {
                    ForEach(model.sections) { section in
                        Section {
                            ForEach(section.rows) { row in
                                content(row.content).padding(.horizontal, 20)
                            }
                        } header: {
                            Text(verbatim: section.title)
                                .font(.headline)
                                .padding(.horizontal, 20)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(.bar)
                                .accessibilityAddTraits(.isHeader)
                        }
                    }
                }
                .padding(.bottom, 14)
            }
            .id(model.systemID)
            .onChange(of: model.selectedKey) {
                if let key = model.selectedKey, !NSWorkspace.shared.isVoiceOverEnabled {
                    withAnimation { proxy.scrollTo(key, anchor: .center) }
                }
            }
        }
    }
    
    @ViewBuilder private func content(_ content: ControlsModel.Row.Content) -> some View {
        switch content {
        case .headline(let title):
            Text(verbatim: title).font(.subheadline.bold()).foregroundStyle(.secondary)
        case .separator:
            Divider()
        case .key(let name, let label):
            HStack {
                Text(verbatim: label).frame(maxWidth: .infinity, alignment: .leading).lineLimit(2)
                KeyButton(label: label, assignment: model.assignments[name] ?? "", symbol: model.assignmentSymbols[name], isSelected: model.selectedKey == name) {
                    model.toggle(name)
                }
            }
            .id(name)
        }
    }
}

private struct KeyButton: View {
    
    let label: String
    let assignment: String
    let symbol: String?
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol) }
                Text(verbatim: assignment)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 6)
            .frame(width: 160, height: 24)
            .background(isSelected ? AnyShapeStyle(.tint.opacity(0.25)) : AnyShapeStyle(.background), in: .rect(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator), lineWidth: isSelected ? 2 : 1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityValue(Text(verbatim: assignment))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Hosting

/// Listens to keyboards and controllers while the Controls pane is in the key window.
final class ControlsPaneController: NSViewController, PreferencePane {
    
    let panelTitle = "Controls"
    let viewSize = ControlsSettingsView.size
    
    private let model = ControlsModel()
    private var eventMonitor: Any?
    private var windowObservers: NotificationTokens?
    
    override func loadView() {
        view = KeyCaptureView(model: model)
        model.selectionDidChange = { [weak self] in
            // Keys typed for a binding must not reach anything else.
            guard let self, model.selectedKey != nil else { return }
            view.window?.makeFirstResponder(view)
        }
    }
    
    override func viewDidAppear() {
        super.viewDidAppear()
        guard let window = view.window else { return }
        if window.isKeyWindow { startListening() }
        let observers = NotificationTokens()
        observers.observe(NSWindow.didBecomeKeyNotification, object: window) { [weak self] _ in self?.startListening() }
        observers.observe(NSWindow.didResignKeyNotification, object: window) { [weak self] _ in self?.stopListening() }
        windowObservers = observers
    }
    
    override func viewWillDisappear() {
        super.viewWillDisappear()
        windowObservers = nil
        stopListening()
        model.stopRumbleTest()
        OEBindingsController.default.synchronize()
    }
    
    private func startListening() {
        guard eventMonitor == nil else { return }
        eventMonitor = OEDeviceManager.shared.addGlobalEventMonitorHandler { [weak self] _, event in
            self?.model.handle(event)
            return false
        }
    }
    
    private func stopListening() {
        model.select(nil)
        guard let eventMonitor else { return }
        OEDeviceManager.shared.removeMonitor(eventMonitor)
        self.eventMonitor = nil
    }
    
    /// Shows the system named in the request to open Settings.
    func preparePane(with notification: Notification) {
        guard notification.userInfo?[PreferencesWindowController.userInfoPanelNameKey] as? String == panelTitle,
              let system = notification.userInfo?[PreferencesWindowController.userInfoSystemIdentifierKey] as? String,
              model.systems.contains(where: { $0.id == system }) else { return }
        model.selectSystem(system)
    }
}

private final class KeyCaptureView: NSView {
    
    private let model: ControlsModel
    
    init(model: ControlsModel) {
        self.model = model
        super.init(frame: NSRect(origin: .zero, size: ControlsSettingsView.size))
        let host = NSHostingView(rootView: ControlsSettingsView(model: model))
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
    
    override var acceptsFirstResponder: Bool { true }
    
    override func keyDown(with event: NSEvent) {
        if model.selectedKey == nil {
            super.keyDown(with: event)
        } else if Int(event.keyCode) == kVK_Escape {
            model.clearSelectedKey()
        }
    }
    
    override func keyUp(with event: NSEvent) {}
}
