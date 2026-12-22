import SwiftUI

/// Import progress, shown under the sidebar while there is something to import or resolve.
struct ImportPanel: View {
    
    let model: ImportModel
    
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Text(NSLocalizedString("Game Scanner", comment: "")).font(.subheadline.bold())
                HStack {
                    ProgressView(value: model.progress).controlSize(.small)
                    if model.phase == .running || model.phase == .paused {
                        Button(action: model.togglePause) {
                            Image(systemName: model.phase == .running ? "pause.fill" : "play.fill")
                        }
                        .help(model.phase == .running ? "Pause" : "Continue")
                    }
                    if model.phase == .running || model.phase == .paused || !model.issues.isEmpty {
                        Button(action: model.confirmCancel) { Image(systemName: "xmark") }
                            .help(NSLocalizedString("Stop", comment: ""))
                    }
                }
                .buttonStyle(.borderless)
                if model.issues.isEmpty || model.phase == .downloadingDatabase {
                    Text(verbatim: model.statusText).font(.subheadline).monospacedDigit().lineLimit(1)
                } else {
                    let format = model.issues.count > 1 ? NSLocalizedString("Resolve %ld Issues", comment: "") : NSLocalizedString("Resolve %ld Issue", comment: "")
                    Button(String(format: format, model.issues.count)) { model.isShowingIssues = true }
                        .controlSize(.small)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
        }
        .background(.regularMaterial)
    }
}

/// Asks which system files are for when several could play them.
struct ImportIssuesSheet: View {
    
    @Bindable var model: ImportModel
    @State private var system: String?
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            List {
                ForEach($model.issues) { $issue in
                    Toggle(isOn: $issue.isChecked) {
                        Text(verbatim: issue.operation.url.lastPathComponent)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .help(issue.operation.sourceURL.path)
                }
            }
            .listStyle(.bordered)
            .contextMenu {
                Button(NSLocalizedString("Select All", comment: "")) { check(true) }
                Button(NSLocalizedString("Deselect All", comment: "")) { check(false) }
            }
            HStack {
                Picker("", selection: $system) {
                    Text(NSLocalizedString("Don't Import Selected", comment: "")).tag(String?.none)
                    Divider()
                    ForEach(model.candidateSystems, id: \.systemIdentifier) { system in
                        Text(verbatim: system.name)
                            .tag(Optional(system.systemIdentifier))
                    }
                }
                .labelsHidden()
                .fixedSize()
                Spacer()
                Button(NSLocalizedString("Cancel", comment: ""), role: .cancel) { model.isShowingIssues = false }
                    .keyboardShortcut(.cancelAction)
                Button(NSLocalizedString("Apply", comment: "")) { model.resolveChecked(with: system) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.issues.contains(where: \.isChecked))
            }
        }
        .padding(20)
        .frame(width: 520, height: 360)
    }
    
    private func check(_ isChecked: Bool) {
        for index in model.issues.indices { model.issues[index].isChecked = isChecked }
    }
}
