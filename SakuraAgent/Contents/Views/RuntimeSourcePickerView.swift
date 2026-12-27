import SwiftUI
import AppKit

/// Asks where a program comes from: the copy already on the Mac, the app's own copy, or a location the person points to.
/// The choice is kept and can be changed later in Settings > Runtimes.
struct RuntimeSourcePickerView: View {
    let kind: RuntimeKind
    let model: RuntimeSettingsModel
    let onDone: () -> Void

    @State private var pendingChange: RuntimeSource?

    private var hasSystemCopy: Bool {
        let candidates = kind == .node ? NodeCommandRunner.systemNodeCandidates : SearxngCommandRunner.systemPython3Candidates
        return candidates.contains { FileManager.default.isExecutableFile(atPath: $0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(appString("Where should \(kind.displayName) come from?")).font(.headline)
            Text(appString("You choose once. SakuraAgent keeps this choice and never switches on its own. You can change it later in Settings > Runtimes."))
                .font(.caption).foregroundStyle(.secondary)

            option(
                title: appString("Use the copy on this Mac"),
                detail: hasSystemCopy
                    ? appString("Uses \(kind.displayName) from Homebrew or the system. Updates come from Homebrew.")
                    : appString("No copy was found on this Mac."),
                isEnabled: hasSystemCopy
            ) { request(.system) }

            option(
                title: appString("Download SakuraAgent's own copy"),
                detail: appString("An official build kept inside SakuraAgent's folder, used only by the app. It does not touch Homebrew or the system. About 25 to 50 MB."),
                isEnabled: !model.busyKinds.contains(kind)
            ) { request(.ownCopy) }

            option(
                title: appString("Choose a location…"),
                detail: appString("Point to an install you already have. It is checked, used as is, and never updated by SakuraAgent."),
                isEnabled: !model.busyKinds.contains(kind)
            ) { chooseLocation() }

            if model.busyKinds.contains(kind) { ProgressView().controlSize(.small) }
            if let message = model.messages[kind] {
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
            HStack { Spacer(); Button(appString("Close"), action: onDone) }
        }
        .padding(20)
        .frame(width: 440)
        .confirmationDialog(
            appString("Change the Python source?"),
            isPresented: Binding(get: { pendingChange != nil }, set: { if !$0 { pendingChange = nil } }),
            titleVisibility: .visible
        ) {
            Button(appString("Change and rebuild")) {
                if let source = pendingChange { apply(source) }
                pendingChange = nil
            }
            Button(appString("Cancel"), role: .cancel) { pendingChange = nil }
        } message: {
            Text(appString("The math (SymPy) and web search (SearXNG) environments are rebuilt from the new Python. They are set up again the next time they are needed."))
        }
    }

    private func option(title: String, detail: String, isEnabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).bold()
                Text(detail).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
        }
        .buttonStyle(.bordered)
        .disabled(!isEnabled)
    }

    private func request(_ source: RuntimeSource) {
        if model.needsConfirmation(changing: kind, to: source) { pendingChange = source } else { apply(source) }
    }

    private func apply(_ source: RuntimeSource) {
        switch source {
        case .system: model.chooseSystem(kind); if model.row(for: kind)?.status == .ready { onDone() }
        case .ownCopy:
            Task {
                await model.installOwnCopy(kind)
                if model.row(for: kind)?.source == .ownCopy, model.row(for: kind)?.status == .ready { onDone() }
            }
        case .chosenLocation: break
        }
    }

    /// `NSOpenPanel`, not `.fileImporter`, like the app's other pickers.
    private func chooseLocation() {
        let panel = NSOpenPanel()
        panel.message = appString("Choose the \(kind.executableName) program")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            await model.chooseLocation(kind, executable: url)
            if model.row(for: kind)?.status == .ready { onDone() }
        }
    }
}
