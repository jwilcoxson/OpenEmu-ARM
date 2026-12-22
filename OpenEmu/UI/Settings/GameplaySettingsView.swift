import SwiftUI
import OpenEmuKit

struct GameplaySettingsView: View {
    
    @AppStorage(OEFullScreenGameWindowKey) private var fullScreen = false
    @AppStorage(OEForcePopoutGameWindowKey) private var forcePopout = true
    @AppStorage("OEPopoutGameWindowIntegerScalingOnly") private var integerScaling = true
    @AppStorage("OEPopoutGameWindowAlwaysOnTop") private var alwaysOnTop = false
    @AppStorage("backgroundPause") private var backgroundPause = true
    @AppStorage("backgroundControllerPlay") private var backgroundControllerPlay = true
    @State private var shaders = ShaderListModel()
    
    var body: some View {
        Form {
            Section {
                Picker(localized("Shader:"), selection: Binding(get: { shaders.defaultShader }, set: shaders.setDefault)) {
                    ShaderPickerItems(system: shaders.system, custom: shaders.custom)
                }
            }
            Section(localized("Window Management:")) {
                Toggle(localized("Always launch games fullscreen"), isOn: $fullScreen)
                Toggle(localized("Always use popout gameplay window"), isOn: $forcePopout)
                Toggle(localized("Always snap popout gameplay window to integer scale"), isOn: $integerScaling)
                Toggle(localized("Always float popout gameplay window on top"), isOn: $alwaysOnTop)
                Toggle(localized("Always pause gameplay when in background"), isOn: $backgroundPause)
                Toggle(localized("Allow playing with controllers when in background"), isOn: $backgroundControllerPlay)
            }
        }
        .settingsForm()
    }
}

/// Shader names, with the ones the user installed below a divider.
struct ShaderPickerItems: View {
    
    let system: [String]
    let custom: [String]
    
    var body: some View {
        ForEach(system, id: \.self) { Text(verbatim: $0).tag($0) }
        if !custom.isEmpty {
            Divider()
            ForEach(custom, id: \.self) { Text(verbatim: $0).tag($0) }
        }
    }
}

@Observable
final class ShaderListModel {
    
    private(set) var system: [String] = []
    private(set) var custom: [String] = []
    private(set) var defaultShader = ""
    @ObservationIgnored private let tokens = NotificationTokens()
    
    init() {
        reload()
        tokens.observe(.shaderModelCustomShadersDidChange) { [weak self] _ in self?.reload() }
    }
    
    private func reload() {
        let store = OEShaderStore.shared
        system = store.sortedSystemShaderNames
        custom = store.sortedCustomShaderNames
        let name = store.defaultShaderName
        defaultShader = (system + custom).contains(name) ? name : system.first ?? ""
    }
    
    /// Changes the default and clears every system's own choice, so it applies everywhere.
    func setDefault(_ name: String) {
        guard let context = OELibraryDatabase.default?.mainThreadContext else { return }
        OEDBSystem.allSystemIdentifiers(in: context).forEach(OESystemShaderStore.shared.resetShader(forSystem:))
        OEShaderStore.shared.defaultShaderName = name
        defaultShader = name
    }
}
