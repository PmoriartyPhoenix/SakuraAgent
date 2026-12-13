import SwiftUI

/// Toolbar control: Auto / 日本語 / English. Picking a specific language
/// always overrides detection; picking "Auto" clears the pin and returns to
/// automatic detection (or `.undetermined` if nothing has been detected
/// yet) — plan: "manual choice always wins over detection".
struct LanguageSelectorView: View {
    var controller: LanguagePreferenceController

    var body: some View {
        Picker(appString("Language"), selection: manualSelectionBinding) {
            Text(autoLabel).tag(SupportedLanguage?.none)
            ForEach(SupportedLanguage.allCases, id: \.self) { language in
                Text(language.nativeName).tag(SupportedLanguage?.some(language))
            }
        }
        .pickerStyle(.menu)
        .help(appString("Choose the language for replies, or let it detect automatically"))
    }

    /// "Auto", shown in the app's current language. `appString` follows the resolved language (what
    /// detection picked, or the manual choice), so the label itself shows that detection took effect.
    private var autoLabel: String {
        appString("Auto")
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
