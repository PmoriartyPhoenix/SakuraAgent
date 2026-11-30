import SwiftUI

/// Toolbar control: Auto / 日本語 / English. Picking a specific language
/// always overrides detection; picking "Auto" clears the pin and returns to
/// automatic detection (or `.undetermined` if nothing has been detected
/// yet) — plan: "manual choice always wins over detection".
struct LanguageSelectorView: View {
    var controller: LanguagePreferenceController

    var body: some View {
        Picker(String(localized: "Language"), selection: manualSelectionBinding) {
            Text(autoLabel).tag(SupportedLanguage?.none)
            Text("日本語").tag(SupportedLanguage?.some(.japanese))
            Text("English").tag(SupportedLanguage?.some(.english))
        }
        .pickerStyle(.menu)
        .help(String(localized: "Choose the language for replies, or let it detect automatically"))
    }

    /// Plain "Auto" previously never changed regardless of what
    /// `InputLanguageDetector` actually resolved — the picker's selection
    /// only ever reflected a *manual* pin, so detection had no visible
    /// effect to check it worked against. Appending what Auto currently
    /// resolves to (when it has resolved anything) surfaces that.
     private var autoLabel: String {
         let locale: Locale

         switch controller.preference {
         case .manual(.japanese), .automatic(.japanese):
             locale = Locale(identifier: "ja")
         case .manual(.english), .automatic(.english):
             locale = Locale(identifier: "en")
         case .undetermined:
             locale = .current // uses the Mac’s system language
         }

         return String(localized: "Auto", locale: locale)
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
