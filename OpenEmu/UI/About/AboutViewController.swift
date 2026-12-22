import SwiftUI

/// The About window's content. Instantiated by Main.storyboard.
final class AboutViewController: NSHostingController<AboutView> {
    
    required init?(coder: NSCoder) {
        super.init(coder: coder, rootView: AboutView())
        sizingOptions = .preferredContentSize
        // The artwork continues under the title bar.
        safeAreaRegions = []
    }
}

struct AboutView: View {
    
    private let version = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
    private let build = Bundle.main.infoDictionary?["OEBuildVersion"] as? String ?? ""
    
    var body: some View {
        ZStack(alignment: .bottom) {
            Image("about_background")
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text(verbatim: "OpenEmu v\(version)")
                    .font(.system(size: 14, weight: .bold))
                if !build.isEmpty {
                    Text(verbatim: build)
                        .font(.system(size: 10))
                        .textSelection(.enabled)
                }
                Link("openemu.org", destination: URL(string: "http://openemu.org")!)
                    .font(.system(size: 12, weight: .bold))
                Text(NSLocalizedString("Special thanks to everyone that made\nOpenEmu possible. To find out more\nabout our contributors, emulator cores,\ndocumentation, licenses and to issue\nbugs please visit us on our GitHub.", comment: "Special thanks message (about window)."))
                    .font(.system(size: NSFont.smallSystemFontSize))
                    .lineSpacing(3)
                    .multilineTextAlignment(.center)
                    .padding(.top, 4)
                Link("github.com/openemu", destination: URL(string: "http://github.com/openemu")!)
                    .font(.system(size: 11, weight: .bold))
            }
            .foregroundStyle(.white)
            .shadow(color: .black, radius: 0, y: 1)
            .padding(.bottom, 22)
        }
        .frame(width: 400, height: 463)
    }
}
