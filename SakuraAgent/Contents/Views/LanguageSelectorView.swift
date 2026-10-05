import SwiftUI

/// Toolbar control: Auto / 日本語 / English. Picking a specific language
/// always overrides detection; picking "Auto" clears the pin and returns to
/// automatic detection (or `.undetermined` if nothing has been detected
/// yet) — plan: "manual choice always wins over detection".
struct LanguageSelectorView: View {
    var controller: LanguagePreferenceController

    var body: some View {
        Picker(String(localized: "Language"), selection: manualSelectionBinding) {
            Text("Auto").tag(SupportedLanguage?.none)
            Text("日本語").tag(SupportedLanguage?.some(.japanese))
            Text("English").tag(SupportedLanguage?.some(.english))
        }
        .pickerStyle(.menu)
    }

    private var manualSelectionBinding: Binding<SupportedLanguage?> {
        Binding(
            get: {
                if case .manual(let language) = controller.preference {
                    return language
                }
                return nil
            },
            set: { controller.selectManualLanguage($0) }
        )
    }
}
