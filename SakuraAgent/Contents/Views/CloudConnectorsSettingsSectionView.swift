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
            Text(appString("Local models are used first. Cloud connectors are optional, off by default, and always marked when used."))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            localRow
            ForEach(ConnectorService.allCases.filter(\.isCloud)) { service in
                Divider()
                cloudRow(for: service)
            }
            Divider()
            modeAllowanceList
            Text(appString("Keys are stored in the macOS Keychain and held in protected memory only while a request needs them. Main-chat use of Claude, OpenAI or Kimi goes through ManifoldKit, which manages its own copy of the key."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        // Side margins like the other settings sections, so nothing touches the window edge.
        .padding(.horizontal, 24)
        .sheet(item: $model.pendingWarningService) { service in
            CloudWarningSheet(service: service, onConfirm: { model.confirmPendingWarning() }, onCancel: { model.cancelPendingWarning() })
        }
    }

    private var localRow: some View {
        HStack {
            Label(ConnectorService.local.displayName, systemImage: ConnectorService.local.symbolName)
                .font(.headline)
            Spacer()
            Text(appString("Always on")).foregroundStyle(.secondary)
        }
    }

    private func cloudRow(for service: ConnectorService) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(service.displayName, systemImage: service.symbolName).font(.headline)
                Spacer()
                Toggle(appString("Enabled"), isOn: Binding(
                    get: { model.isEnabled(service) },
                    set: { isOn in
                        if isOn { model.requestEnable(service) } else { model.disable(service) }
                    }
                ))
                .toggleStyle(.switch)
                .disabled(!model.hasKey(for: service))
            }
            // The key field gets the full width; its buttons sit on their own line below it.
            SecureField(model.hasKey(for: service) ? appString("Key saved — enter a new one to replace") : appString("API key"),
                        text: Binding(get: { enteredKeyText[service] ?? "" }, set: { enteredKeyText[service] = $0 }))
                .textFieldStyle(.roundedBorder)
            HStack {
                Button(appString("Save Key")) {
                    model.saveKey(enteredText: enteredKeyText[service] ?? "", for: service)
                    enteredKeyText[service] = nil
                }
                .help(appString("Store this API key securely in your Keychain"))
                .disabled((enteredKeyText[service] ?? "").isEmpty)
                Button(appString("Remove")) { model.removeKey(for: service) }
                .help(appString("Delete the saved API key for this service"))
                    .disabled(!model.hasKey(for: service))
                Button(appString("Test Connection")) { Task { await model.testConnection(for: service) } }
                .help(appString("Send a small test request to check that the key works"))
                    .disabled(!model.hasKey(for: service))
                Spacer()
            }
            statusLabel(for: service)
            modelField(for: service)
        }
    }

    @ViewBuilder
    private func modelField(for service: ConnectorService) -> some View {
        let names = model.availableModelNames[service] ?? []
        HStack {
            Text(appString("Model")).foregroundStyle(.secondary).fixedSize()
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
        case .connected(let count): Label(appString("Connected (\(count) models)"), systemImage: "checkmark.circle").foregroundStyle(.green)
        case .failed(let message): Label(message, systemImage: "xmark.octagon").foregroundStyle(.red).lineLimit(3).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var modeAllowanceList: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(appString("Allow cloud in these modes")).font(.headline)
            ForEach(AssistantMode.allCases) { mode in
                Toggle(isOn: Binding(get: { model.isCloudAllowed(in: mode) }, set: { model.setCloudAllowed($0, in: mode) })) {
                    VStack(alignment: .leading) {
                        Text(mode.displayName)
                        if mode == .homeworkHelper {
                            Text(appString("Sensitive: homework and scanned pages would leave this Mac.")).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
    }
}
