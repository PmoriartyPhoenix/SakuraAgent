import SwiftUI

/// Settings → Chat Triggers: the built-in translate/kanji-lookup pairs,
/// read-only (no delete control — confirmed "unchangeable"), plus the
/// user's own custom triggers with delete, and an "Add…" sheet.
struct ChatTriggerSettingsSectionView: View {
    @State private var customTriggers: [ChatTrigger] = []
    @State private var isShowingAddSheet = false

    private let store = ChatTriggerSettingsStore()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(appString("Built-in"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            ForEach(ChatTrigger.builtIns) { trigger in
                triggerRow(trigger, isRemovable: false)
            }

            Divider()

            HStack {
                Text(appString("Custom"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(appString("Add…")) { isShowingAddSheet = true }
                .help(appString("Add a custom trigger phrase"))
            }
            if customTriggers.isEmpty {
                Text(appString("No custom triggers yet."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(customTriggers) { trigger in
                    triggerRow(trigger, isRemovable: true)
                }
            }
        }
        .padding(.horizontal, 24)
        .onAppear(perform: reload)
        .sheet(isPresented: $isShowingAddSheet) {
            AddChatTriggerSheetView(store: store) {
                isShowingAddSheet = false
                reload()
            }
        }
    }

    private func triggerRow(_ trigger: ChatTrigger, isRemovable: Bool) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(trigger.action.summary).font(.body)
                Text(trigger.phrases.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                // A custom trigger also shows its prompt, so it's clear what it asks the model.
                if !trigger.isBuiltIn {
                    Text(trigger.action.instruction)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(2)
                }
            }
            Spacer()
            if isRemovable {
                Button {
                    store.removeCustomTrigger(id: trigger.id)
                    reload()
                } label: {
                    Image(systemName: "trash")
                }
                .help(appString("Delete this trigger"))
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func reload() {
        customTriggers = store.customTriggers
    }
}
