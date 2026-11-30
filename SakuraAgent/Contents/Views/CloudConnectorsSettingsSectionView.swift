import SwiftUI

/// Settings → Connectors. "This Mac" is always on; cloud rows are off by
/// default and each needs a key, a successful test, and the privacy
/// confirmation. A separate list controls which modes may use cloud at all.
struct CloudConnectorsSettingsSectionView: View {
    @State private var model = ConnectorsSettingsModel()
    // Key text lives only while typing; it is cleared the moment it's saved.
    @State private var enteredKeyText: [ConnectorService: String] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(String(localized: "Local models are used first. Cloud connectors are optional, off by default, and always marked when used."))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            localRow
            ForEach(ConnectorService.allCases.filter(\.isCloud)) { service in
                Divider()
                cloudRow(for: service)
            }
            Divider()
            modeAllowanceList
            Text(String(localized: "Keys are stored in the macOS Keychain and held in protected memory only while a request needs them. Main-chat use of Claude, OpenAI or Kimi goes through ManifoldKit, which manages its own copy of the key."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .sheet(item: $model.pendingWarningService) { service in
            CloudWarningSheet(service: service, onConfirm: { model.confirmPendingWarning() }, onCancel: { model.cancelPendingWarning() })
        }
    }

    private var localRow: some View {
        HStack {
            Label(ConnectorService.local.displayName, systemImage: ConnectorService.local.symbolName)
                .font(.headline)
            Spacer()
            Text(String(localized: "Always on")).foregroundStyle(.secondary)
        }
    }

    private func cloudRow(for service: ConnectorService) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(service.displayName, systemImage: service.symbolName).font(.headline)
                Spacer()
                Toggle(String(localized: "Enabled"), isOn: Binding(
                    get: { model.isEnabled(service) },
                    set: { isOn in
                        if isOn { model.requestEnable(service) } else { model.disable(service) }
                    }
                ))
                .toggleStyle(.switch)
                .disabled(!model.hasKey(for: service))
            }
            HStack {
                SecureField(model.hasKey(for: service) ? String(localized: "Key saved — enter a new one to replace") : String(localized: "API key"),
                            text: Binding(get: { enteredKeyText[service] ?? "" }, set: { enteredKeyText[service] = $0 }))
                    .textFieldStyle(.roundedBorder)
                Button(String(localized: "Save Key")) {
                    model.saveKey(enteredText: enteredKeyText[service] ?? "", for: service)
                    enteredKeyText[service] = nil
                }
                .help(String(localized: "Store this API key securely in your Keychain"))
                .disabled((enteredKeyText[service] ?? "").isEmpty)
                Button(String(localized: "Remove")) { model.removeKey(for: service) }
                .help(String(localized: "Delete the saved API key for this service"))
                    .disabled(!model.hasKey(for: service))
            }
            HStack {
                Button(String(localized: "Test Connection")) { Task { await model.testConnection(for: service) } }
                .help(String(localized: "Send a small test request to check that the key works"))
                    .disabled(!model.hasKey(for: service))
                statusLabel(for: service)
            }
            modelField(for: service)
        }
    }

    @ViewBuilder
    private func modelField(for service: ConnectorService) -> some View {
        let names = model.availableModelNames[service] ?? []
        HStack {
            Text(String(localized: "Model")).foregroundStyle(.secondary)
            if names.isEmpty {
                TextField(service.defaultModelName, text: Binding(get: { model.modelName(for: service) }, set: { model.setModelName($0, for: service) }))
                    .textFieldStyle(.roundedBorder)
            } else {
                Picker("", selection: Binding(get: { model.modelName(for: service) }, set: { model.setModelName($0, for: service) })) {
                    ForEach(names, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden()
            }
        }
    }

    @ViewBuilder
    private func statusLabel(for service: ConnectorService) -> some View {
        switch model.status(for: service) {
        case .notTested: EmptyView()
        case .testing: ProgressView().controlSize(.small)
        case .connected(let count): Label(String(localized: "Connected (\(count) models)"), systemImage: "checkmark.circle").foregroundStyle(.green)
        case .failed(let message): Label(message, systemImage: "xmark.octagon").foregroundStyle(.red).lineLimit(2)
        }
    }

    private var modeAllowanceList: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(String(localized: "Allow cloud in these modes")).font(.headline)
            ForEach(AssistantMode.allCases) { mode in
                Toggle(isOn: Binding(get: { model.isCloudAllowed(in: mode) }, set: { model.setCloudAllowed($0, in: mode) })) {
                    VStack(alignment: .leading) {
                        Text(mode.displayName)
                        if mode == .homeworkHelper {
                            Text(String(localized: "Sensitive: homework and scanned pages would leave this Mac.")).font(.caption).foregroundStyle(.orange)
                        }
                    }
                }
            }
        }
    }
}
