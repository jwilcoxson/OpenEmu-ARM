import SwiftUI

/// The first screen a new user sees. The cores are bundled, so there is nothing to set up.
final class WelcomeController: NSHostingController<WelcomeView> {
    
    /// Named after the setup assistant this replaced, so existing users don't see it again.
    static let hasFinishedKey = "setupAssistantFinished"
    
    init(completion: @escaping () -> Void) {
        super.init(rootView: WelcomeView {
            UserDefaults.standard.set(true, forKey: Self.hasFinishedKey)
            completion()
        })
        sizingOptions = []
    }
    
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

struct WelcomeView: View {
    
    let start: () -> Void
    
    var body: some View {
        VStack(spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 128, height: 128)
                .accessibilityHidden(true)
            Text(localized("Welcome to OpenEmu!"))
                .font(.largeTitle.bold())
            Text(localized("Great! You are all setup now and ready to get gaming!\n\nRemember you can change both your keyboard and gamepad controls for yourself and other players via the Preferences at any time."))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
                .foregroundStyle(.secondary)
            Button(localized("Go"), action: start)
                .buttonStyle(.glassProminent)
                .controlSize(.extraLarge)
                .keyboardShortcut(.defaultAction)
                .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
    }
}
