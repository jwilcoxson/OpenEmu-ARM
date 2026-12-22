import SwiftUI

/// Hosts a SwiftUI view as one tab of the Settings window.
final class SettingsPaneController<Content: View>: NSHostingController<Content>, PreferencePane {
    
    let panelTitle: String
    
    init(_ title: String, @ViewBuilder content: () -> Content) {
        panelTitle = title
        super.init(rootView: content())
        sizingOptions = .preferredContentSize
    }
    
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    var viewSize: NSSize {
        sizeThatFits(in: NSSize(width: 10_000, height: 10_000))
    }
}

extension View {
    /// A form that is as tall as its content, so the Settings window can take its size.
    func settingsForm(width: CGFloat = 540) -> some View {
        formStyle(.grouped)
            .scrollDisabled(true)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: width)
    }
}
