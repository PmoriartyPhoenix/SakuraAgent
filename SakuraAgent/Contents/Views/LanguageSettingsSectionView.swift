import SwiftUI

/// Settings' first section: choose the app's language. Auto follows the system
/// language and then whatever language the user writes in; the others pin one.
/// The app's own text switches at once; because macOS fixes the language of
/// menus and system dialogs at launch, a change that needs it also offers a restart.
struct LanguageSettingsSectionView: View {
    var controller: LanguagePreferenceController
    var restartPlanner = AppLanguageRestartPlanner()

    /// The choice waiting on the restart prompt, wrapped so `nil` (Auto) can be told apart from "no prompt".
    @State private var pendingSelection: PendingLanguageSelection?

    private struct PendingLanguageSelection {
        let language: SupportedLanguage?
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker(appString("Language"), selection: selectionBinding) {
                Text(appString("Auto")).tag(SupportedLanguage?.none)
                ForEach(SupportedLanguage.allCases, id: \.self) { language in
                    Text(language.nativeName).tag(SupportedLanguage?.some(language))
                }
            }
            .pickerStyle(.radioGroup)

            Text(appString("Auto starts in your Mac's language and switches to the language you write in."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        // Same side margin as the other Settings sections, so text never sits on the window edge.
        .padding(.horizontal, 24)
        .alert(
            appString("Restart required"),
            isPresented: Binding(get: { pendingSelection != nil }, set: { if !$0 { pendingSelection = nil } }),
            presenting: pendingSelection
        ) { pending in
            Button(appString("Restart")) {
                restartPlanner.applyForNextLaunch(selection: pending.language)
                AppRelauncher.relaunch()
            }
            Button(appString("Cancel"), role: .cancel) {}
        } message: { _ in
            Text(appString("A restart is required for full language compatibility. Press Restart to restart now, or Cancel to continue with partial functionality."))
        }
    }

    /// The language is applied right away; the restart prompt only adds full coverage.
    private var selectionBinding: Binding<SupportedLanguage?> {
        Binding(
            get: {
                if case .manual(let language) = controller.preference { return language }
                return nil
            },
            set: { newSelection in
                controller.selectManualLanguage(newSelection)
                if restartPlanner.needsRestart(forSelection: newSelection) {
                    pendingSelection = PendingLanguageSelection(language: newSelection)
                }
            }
        )
    }
}
