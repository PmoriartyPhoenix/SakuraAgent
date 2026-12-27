import SwiftUI
import AppKit

/// Settings > Runtimes: where Node and Python come from, with the way to change, update, remove or find each one.
struct RuntimesSettingsSectionView: View {
    @State private var model = RuntimeSettingsModel()
    @State private var pickerKind: RuntimeKind?
    @State private var confirmRemoval: RuntimeKind?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(appString("Where the programs SakuraAgent runs come from. Your choice is kept and never switched automatically."))
                .font(.subheadline).foregroundStyle(.secondary)
            ForEach(model.rows) { row in
                rowView(row)
                Divider()
            }
        }
        .padding(.horizontal)
        .task {
            model.refresh()
            for kind in RuntimeKind.allCases { await model.checkForUpdate(kind) }
        }
        .sheet(item: $pickerKind) { kind in
            RuntimeSourcePickerView(kind: kind, model: model) { pickerKind = nil; model.refresh() }
        }
        .confirmationDialog(
            appString("Remove SakuraAgent's own copy?"),
            isPresented: Binding(get: { confirmRemoval != nil }, set: { if !$0 { confirmRemoval = nil } }),
            titleVisibility: .visible
        ) {
            Button(appString("Remove"), role: .destructive) {
                if let kind = confirmRemoval { model.removeOwnCopy(kind) }
                confirmRemoval = nil
            }
            Button(appString("Cancel"), role: .cancel) { confirmRemoval = nil }
        } message: {
            Text(appString("Only the copy SakuraAgent downloaded is deleted. You will be asked where to get it from again."))
        }
    }

    private func rowView(_ row: RuntimeStatusRow) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(row.kind.displayName).font(.headline)
                Spacer()
                statusLabel(row)
            }
            Text(sourceDescription(row.source)).font(.callout)
            if let path = row.path {
                Text(path).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            }
            if let version = row.version { Text(appString("Version \(version)")).font(.caption).foregroundStyle(.secondary) }
            if row.status == .missing {
                Text(appString("The chosen copy can't be found. Repair it by downloading again, or choose another source. Nothing was switched for you."))
                    .font(.caption).foregroundStyle(.orange)
            }
            if let available = model.updateAvailable[row.kind] {
                Text(appString("A newer build is available: \(available.description)")).font(.caption)
            }
            if let message = model.messages[row.kind] { Text(message).font(.caption).foregroundStyle(.secondary) }
            HStack {
                Button(row.source == nil ? appString("Choose source…") : appString("Change source…")) { pickerKind = row.kind }
                if row.source == .ownCopy {
                    if row.status == .missing {
                        Button(appString("Repair")) { Task { await model.installOwnCopy(row.kind) } }
                    } else {
                        Button(model.updateAvailable[row.kind] == nil ? appString("Reinstall") : appString("Update")) {
                            Task { await (model.updateAvailable[row.kind] == nil ? model.installOwnCopy(row.kind) : model.updateOwnCopy(row.kind)) }
                        }
                    }
                    Button(appString("Remove"), role: .destructive) { confirmRemoval = row.kind }
                }
                if let path = row.path {
                    Button(appString("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
                }
                if model.busyKinds.contains(row.kind) { ProgressView().controlSize(.small) }
            }
            .disabled(model.busyKinds.contains(row.kind))
        }
    }

    @ViewBuilder
    private func statusLabel(_ row: RuntimeStatusRow) -> some View {
        switch row.status {
        case .ready: Label(appString("Ready"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .missing: Label(appString("Missing"), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        case .notChosen: Label(appString("Not set up"), systemImage: "circle.dashed").foregroundStyle(.secondary)
        }
    }

    private func sourceDescription(_ source: RuntimeSource?) -> String {
        switch source {
        case .system: appString("Source: the copy on this Mac (system or Homebrew)")
        case .ownCopy: appString("Source: SakuraAgent's own copy")
        case .chosenLocation: appString("Source: a location you chose (never updated by SakuraAgent)")
        case nil: appString("No source chosen yet")
        }
    }
}
