import SwiftUI

/// One in-progress add/edit form value. `existingKey == nil` means a
/// brand-new entry; set to the row's existing key when editing one in
/// place, so saving overwrites that row via
/// `UserPreferenceMemoryStore.upsert(key:category:value:)` exactly like
/// re-learning the same fact through chat would, instead of adding a
/// second, possibly-contradicting row.
private struct PreferenceDraft: Identifiable {
    var existingKey: String?
    var category: UserPreferenceCategory
    var value: String
    var id: String { existingKey ?? "new" }
}

/// Lets the user see, add, and edit what `UserPreferenceMemoryStore` has
/// learned about them — opened from `MainChatWindowView`'s toolbar as a
/// sibling `Window` scene (`id: "user-preference-memory"`), self-contained
/// like `DictionaryLookupWindowView` rather than sharing live chat state.
struct UserPreferenceMemoryWindowView: View {
    @State private var preferences: [UserPreferenceFact] = []
    @State private var isLoading = true
    @State private var draft: PreferenceDraft?

    private let store = UserPreferenceMemoryStore()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(String(localized: "What SakuraAgent has learned about you"))
                    .font(.headline)
                Spacer()
                Button {
                    draft = PreferenceDraft(existingKey: nil, category: .other, value: "")
                } label: {
                    Label(String(localized: "Add"), systemImage: "plus")
                }
                .help(String(localized: "Add a preference for the assistant to remember"))
            }

            Group {
                if isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                } else if preferences.isEmpty {
                    Text(String(localized: "Nothing learned yet. SakuraAgent picks up durable preferences — your background, goals, or how you like things explained — as you chat, or you can add one yourself."))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                        .padding()
                } else {
                    List(preferences, id: \.key) { preference in
                        row(for: preference)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding()
        .frame(minWidth: 460, minHeight: 420)
        .task { await reload() }
        .sheet(item: $draft) { draft in
            PreferenceEditorView(draft: draft, onSave: save)
        }
    }

    private func row(for preference: UserPreferenceFact) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text((UserPreferenceCategory(rawValue: preference.category) ?? .other).displayName)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                Text(preference.value)
                    .font(.body)
            }
            Spacer()
            Button {
                draft = PreferenceDraft(
                    existingKey: preference.key,
                    category: UserPreferenceCategory(rawValue: preference.category) ?? .other,
                    value: preference.value
                )
            } label: {
                Image(systemName: "pencil")
            }
            .help(String(localized: "Edit this preference"))
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Edit"))
            Button(role: .destructive) {
                delete(preference)
            } label: {
                Image(systemName: "trash")
            }
            .help(String(localized: "Delete this preference"))
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Delete"))
        }
        .padding(.vertical, 4)
    }

    private func reload() async {
        preferences = await store.allEntries()
            .sorted { $0.category == $1.category ? $0.key < $1.key : $0.category < $1.category }
        isLoading = false
    }

    private func delete(_ preference: UserPreferenceFact) {
        Task {
            await store.remove(key: preference.key)
            await reload()
        }
    }

    private func save(_ draft: PreferenceDraft) {
        Task {
            await store.upsert(key: draft.existingKey ?? draft.value, category: draft.category.rawValue, value: draft.value)
            await reload()
        }
    }
}

/// The add/edit sheet. A category picker plus a free-text value field —
/// the normalized, machine-facing `key` is never shown to the user, same
/// as the automatic learning path never surfaces it.
private struct PreferenceEditorView: View {
    @State var draft: PreferenceDraft
    let onSave: (PreferenceDraft) -> Void
    @Environment(\.dismiss) private var dismiss

    private var isValid: Bool {
        !draft.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        Form {
            Picker(String(localized: "Category"), selection: $draft.category) {
                ForEach(UserPreferenceCategory.allCases) { category in
                    Text(category.displayName).tag(category)
                }
            }
            TextField(String(localized: "What should SakuraAgent remember?"), text: $draft.value, axis: .vertical)
                .lineLimit(3...6)
        }
        .padding()
        .frame(minWidth: 380)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(String(localized: "Cancel")) { dismiss() }
                .help(String(localized: "Close without saving your changes"))
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(String(localized: "Save")) {
                    onSave(draft)
                    dismiss()
                }
                .help(String(localized: "Save this preference"))
                .disabled(!isValid)
            }
        }
    }
}
