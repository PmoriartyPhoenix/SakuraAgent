import SwiftUI

/// The greeting at the top of an empty chat. The fixed greeting shows at once;
/// when the model's wording arrives it replaces it. It is asked for again only when
/// the language or the part of the day changes.
struct GreetingLineView: View {
    let language: SupportedLanguage
    /// Asks the model for the greeting; returns the fixed greeting if it can't.
    let generate: (SupportedLanguage, GreetingTimeOfDay) async -> String

    @State private var modelGreeting: String?

    private var timeOfDay: GreetingTimeOfDay { GreetingTimeOfDay(date: Date()) }

    var body: some View {
        let currentTimeOfDay = timeOfDay
        Text(modelGreeting ?? StartupGreetingGenerator.fallbackGreeting(language: language, timeOfDay: currentTimeOfDay))
            .font(.title3.weight(.semibold))
            .multilineTextAlignment(.center)
            .task(id: "\(language.rawValue)-\(currentTimeOfDay.rawValue)") {
                modelGreeting = nil
                modelGreeting = await generate(language, currentTimeOfDay)
            }
    }
}
