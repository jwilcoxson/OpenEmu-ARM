import SwiftUI
import OpenEmuKit

/// A floating panel for adjusting the running game's shader.
final class ShaderParametersWindowController: NSWindowController, NSWindowDelegate {
    
    private let model: ShaderParametersModel
    
    init(control: ShaderControl) {
        model = ShaderParametersModel(control: control)
        let panel = NSPanel(contentRect: NSRect(x: 196, y: 240, width: 360, height: 440),
                            styleMask: [.titled, .closable, .resizable, .utilityWindow], backing: .buffered, defer: true)
        super.init(window: panel)
        
        panel.title = NSLocalizedString("Shader Parameters", comment: "Window title: Shader parameters customisation window")
        panel.isReleasedWhenClosed = false
        panel.contentViewController = ShaderParametersController(model: model)
        panel.setContentSize(NSSize(width: 360, height: 440))
        panel.contentMinSize = NSSize(width: 320, height: 240)
        panel.delegate = self
    }
    
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func showWindow(_ sender: Any?) {
        model.start()
        super.showWindow(sender)
    }
    
    func windowWillClose(_ notification: Notification) {
        model.stop()
    }
}

/// Handles Copy and Paste from the Edit menu.
private final class ShaderParametersController: NSHostingController<ShaderParametersView>, NSMenuItemValidation {
    
    private let model: ShaderParametersModel
    
    init(model: ShaderParametersModel) {
        self.model = model
        super.init(rootView: ShaderParametersView(model: model))
        sizingOptions = []
    }
    
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func viewDidAppear() {
        super.viewDidAppear()
        model.undoManager = undoManager
    }
    
    @IBAction func copy(_ sender: Any?) { model.copy() }
    @IBAction func paste(_ sender: Any?) { model.paste() }
    
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        menuItem.action == #selector(paste(_:)) ? model.canPaste : true
    }
}

@Observable
final class ShaderParametersModel {
    
    struct NamedPreset: Identifiable {
        let name: String
        let preset: ShaderPreset
        var id: String { preset.id }
    }
    
    private(set) var groups: [ShaderParamGroupValue] = []
    private(set) var values: [String: Double] = [:]
    private(set) var presets: [NamedPreset] = []
    private(set) var presetID = ""
    private(set) var shaderName = ""
    private(set) var isDefaultPreset = true
    
    @ObservationIgnored weak var undoManager: UndoManager?
    @ObservationIgnored private let control: ShaderControl
    @ObservationIgnored private var parameters: [ShaderParamValue] = []
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    @ObservationIgnored private var pendingSave: Task<Void, Never>?
    
    init(control: ShaderControl) {
        self.control = control
    }
    
    var presetName: String { control.preset.name }
    
    func start() {
        guard observations.isEmpty else { return }
        control.helper?.setEffectsMode(.displayAlways)
        observations = [
            control.observe(\.preset) { [weak self] _, _ in
                guard let self else { return }
                undoManager?.removeAllActions(withTarget: self)
                loadPreset()
            },
            control.observe(\.presets) { [weak self] _, _ in self?.loadPresetList() },
        ]
        loadPreset()
        loadPresetList()
    }
    
    func stop() {
        observations = []
        control.helper?.setEffectsMode(.reflectPaused)
    }
    
    private func loadPreset() {
        let preset = control.preset
        presetID = preset.id
        isDefaultPreset = preset.isDefault
        if shaderName != preset.shader.name {
            shaderName = preset.shader.name
            groups = preset.shader.readGroups().filter { !$0.hidden }
            parameters = groups.flatMap(\.parameters)
        }
        // These values are what the core already uses, so there is nothing to send.
        parameters.apply(parameters: preset.parameters)
        refreshValues()
        parameters.forEach { control.setValue(CGFloat($0.value.doubleValue), forParameter: $0.name) }
    }
    
    /// Presets can share a name; those get their creation date added.
    private func loadPresetList() {
        let sorted = control.presets.sorted()
        let counts = Dictionary(grouping: sorted, by: \.name).mapValues(\.count)
        presets = sorted.map {
            let isUnique = counts[$0.name] == 1
            let name = isUnique ? $0.name : "\($0.name) (\($0.createdAt.formatted(date: .numeric, time: .standard)))"
            return NamedPreset(name: name, preset: $0)
        }
    }
    
    private func refreshValues() {
        values = Dictionary(parameters.map { ($0.name, $0.value.doubleValue) }, uniquingKeysWith: { $1 })
    }
    
    // MARK: - Parameters
    
    func set(_ value: Double, for parameter: ShaderParamValue) {
        parameter.value = value as NSNumber
        values[parameter.name] = value
        control.setValue(CGFloat(value), forParameter: parameter.name)
        saveSoon()
    }
    
    private func apply(_ parameters: [String: Double], undoName: String) {
        let old = Dictionary(changedParams: self.parameters)
        undoManager?.registerUndo(withTarget: self) { $0.apply(old, undoName: undoName) }
        undoManager?.setActionName(undoName)
        
        self.parameters.apply(parameters: parameters)
        refreshValues()
        self.parameters.forEach { control.setValue(CGFloat($0.value.doubleValue), forParameter: $0.name) }
        saveSoon()
    }
    
    /// Sliders change many times a second; write once they settle.
    private func saveSoon() {
        pendingSave?.cancel()
        pendingSave = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            control.writeParameters(parameters)
        }
    }
    
    func resetAll() {
        apply([:], undoName: NSLocalizedString("Reset parameters", comment: "undo action: Reset shader parameters"))
    }
    
    // MARK: - Copy and Paste
    
    private var clipboardPreset: ShaderPresetData? {
        guard let text = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              let preset = try? ShaderPresetTextReader.read(text: text), !preset.shader.isEmpty
        else { return nil }
        return preset
    }
    
    var canPaste: Bool { clipboardPreset != nil }
    
    func copy() {
        let preset = ShaderPresetData(name: "Unnamed shader preset", shader: shaderName, parameters: Dictionary(changedParams: parameters))
        guard let text = try? ShaderPresetTextWriter.write(preset: preset, options: [.shader]) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
    
    func paste() {
        guard let preset = clipboardPreset else { return }
        if preset.shader == shaderName {
            apply(preset.parameters, undoName: NSLocalizedString("Paste parameters", comment: "undo: Paste parameter values"))
        } else if let text = try? ShaderPresetTextWriter.write(preset: preset, options: []),
                  let shader = OEShaderStore.shared.shader(withName: preset.shader) {
            OESystemShaderStore.shared.write(parameters: text, forShader: preset.shader, identifier: control.systemIdentifier)
            control.changeShader(shader)
        }
    }
    
    // MARK: - Shaders and Presets
    
    func selectShader(_ name: String) {
        guard name != shaderName, let shader = OEShaderStore.shared.shader(withName: name) else { return }
        control.changeShader(shader)
    }
    
    func selectPreset(_ id: String) {
        guard let preset = presets.first(where: { $0.id == id })?.preset else { return }
        change(to: preset)
    }
    
    private func change(to preset: ShaderPreset, then completion: @escaping () throws -> Void = {}) {
        Task { @MainActor in
            do {
                try await control.changePreset(preset)
                try completion()
            } catch {
                NSApp.presentError(error)
            }
        }
    }
    
    func createPreset(named name: String) {
        let current = control.preset
        let preset = ShaderPreset(name: name, shader: current.shader, parameters: current.parameters)
        do {
            try control.savePreset(preset)
            change(to: preset)
        } catch {
            NSApp.presentError(error)
        }
    }
    
    func renamePreset(to name: String) {
        control.preset.name = name
        do {
            try control.savePreset(control.preset)
        } catch {
            NSApp.presentError(error)
        }
        loadPresetList()
    }
    
    func deletePreset() {
        let old = control.preset
        guard OEAlert.deleteShaderPreset(name: old.name).runModal() == .alertFirstButtonReturn,
              let next = presets.first(where: { $0.id != old.id })?.preset else { return }
        change(to: next) { try self.control.deletePreset(old) }
    }
    
    /// Why a preset can't have this name, or nil if it can.
    static func problem(withPresetName name: String) -> String? {
        if name.isEmpty {
            return NSLocalizedString("A name is required.", comment: "warning: Displayed when user enters a zero-length shader preset name")
        }
        if let invalid = name.first(where: { "\"#".contains($0) }) {
            return .localizedStringWithFormat(NSLocalizedString("Name must not contain “%@.”", comment: "warning: Displayed when user enters a shader preset name containing an invalid character"), String(invalid))
        }
        return nil
    }
}

struct ShaderParametersView: View {
    
    private enum Naming { case new, rename }
    
    let model: ShaderParametersModel
    @State private var shaders = ShaderListModel()
    @State private var naming: Naming?
    @State private var name = ""
    
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker(NSLocalizedString("Select Shader", comment: "Menu: Show a list of shaders the user may choose from"), selection: Binding(get: { model.shaderName }, set: model.selectShader)) {
                    ShaderPickerItems(system: shaders.system, custom: shaders.custom)
                }
                .labelsHidden()
                Picker(localized("Preset"), selection: Binding(get: { model.presetID }, set: model.selectPreset)) {
                    ForEach(model.presets) { Text(verbatim: $0.name).tag($0.id) }
                }
                .labelsHidden()
                Menu {
                    Button(localized("New Preset")) { name = ""; naming = .new }
                    Button(localized("Rename")) { name = model.presetName; naming = .rename }
                        .disabled(model.isDefaultPreset)
                    Button(localized("Delete"), role: .destructive, action: model.deletePreset)
                        .disabled(model.isDefaultPreset)
                    Divider()
                    Button(localized("Copy"), action: model.copy)
                    Button(localized("Paste"), action: model.paste)
                    Divider()
                    Button(localized("Reset All"), action: model.resetAll)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuIndicator(.hidden)
                .fixedSize()
            }
            .padding(10)
            Divider()
            parameters
        }
        .sheet(isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) { namingSheet }
    }
    
    @ViewBuilder private var parameters: some View {
        if model.groups.allSatisfy(\.parameters.isEmpty) {
            ContentUnavailableView(NSLocalizedString("No parameters available.", comment: ""), systemImage: "slider.horizontal.3")
        } else {
            Form {
                ForEach(model.groups, id: \.self) { group in
                    Section(model.groups.count > 1 ? group.desc : "") {
                        ForEach(group.parameters, id: \.name) { parameter in
                            ShaderParameterRow(parameter: parameter, value: Binding(
                                get: { model.values[parameter.name] ?? parameter.initial.doubleValue },
                                set: { model.set($0, for: parameter) }))
                        }
                    }
                }
            }
            .formStyle(.grouped)
        }
    }
    
    private var namingSheet: some View {
        let problem = ShaderParametersModel.problem(withPresetName: name)
        return VStack(alignment: .leading, spacing: 12) {
            TextField(localized("Name:"), text: $name)
            Text(verbatim: problem ?? " ").font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button(localized("Cancel"), role: .cancel) { naming = nil }
                    .keyboardShortcut(.cancelAction)
                Button(localized("Save Preset")) {
                    if naming == .new { model.createPreset(named: name) } else { model.renamePreset(to: name) }
                    naming = nil
                }
                .keyboardShortcut(.defaultAction)
                .disabled(problem != nil)
            }
        }
        .padding()
        .frame(width: 320)
    }
}

private struct ShaderParameterRow: View {
    
    let parameter: ShaderParamValue
    @Binding var value: Double
    
    private var range: ClosedRange<Double> {
        let low = parameter.minimum.doubleValue
        return low...max(low, parameter.maximum.doubleValue)
    }
    private var step: Double { parameter.step.doubleValue }
    
    var body: some View {
        if range == 0...1, step == 1 {
            Toggle(parameter.desc, isOn: Binding(get: { value != 0 }, set: { value = $0 ? 1 : 0 }))
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: parameter.desc)
                HStack {
                    Slider(value: $value, in: range)
                        .accessibilityLabel(parameter.desc)
                    TextField(parameter.desc, value: Binding(get: { value }, set: { value = min(max($0, range.lowerBound), range.upperBound) }),
                              format: .number.precision(.fractionLength(0...4)))
                        .labelsHidden()
                        .multilineTextAlignment(.trailing)
                        .frame(width: 64)
                    Stepper(parameter.desc, value: $value, in: range, step: step > 0 ? step : 0.01)
                        .labelsHidden()
                }
            }
        }
    }
}

extension Array where Element == ShaderParamValue {
    /// Sets the given values and resets every other parameter.
    func apply(parameters: [String: Double]) {
        for parameter in self {
            parameter.value = parameters[parameter.name].map { $0 as NSNumber } ?? parameter.initial
        }
    }
}
