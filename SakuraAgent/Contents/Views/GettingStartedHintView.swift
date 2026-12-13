import SwiftUI

/// What an empty chat tells someone about how to begin: how the mode gets
/// chosen (or what the chosen mode expects first), where an earlier chat can be
/// picked from, and how the language works. Shown whenever the open chat is empty,
/// that is, at launch or after "New Chat", and gone once an earlier chat is picked.
struct GettingStartedHintView: View {
    /// Where a line written for translation puts a button's icon.
    static let iconToken = "[[icon]]"

    let isAutoModeEnabled: Bool
    let mode: AssistantMode

    /// The "how do I start" line: in Auto the mode picks itself from what is typed;
    /// otherwise it is the chosen mode's own starting instructions.
    static func startText(isAutoModeEnabled: Bool, mode: AssistantMode) -> String {
        if isAutoModeEnabled {
            return appString("Start typing a message and SakuraAgent will choose the mode automatically; you can also pick one from the dropdown.")
        }
        return mode.howToStart
    }

    /// Tells people they can speak instead of typing.
    static var microphoneText: String {
        appString("To speak instead of typing, press the [[icon]] microphone button.")
    }

    /// Tells people they can go back to an earlier chat instead.
    static var historyText: String {
        appString("To continue an earlier chat, pick it with the [[icon]] history button.")
    }

    /// How the language choice works, shown under the start line.
    static var languageText: String {
        appString("Language: choose Auto, 日本語, or English from the Language menu; Auto starts in your Mac's language and follows the language you write in.")
    }

    /// `template` with the button's icon drawn, in the accent color, where the icon token is.
    /// Written as one string so a translation can put the icon wherever its word order needs.
    static func text(_ template: String, buttonSymbol: String?) -> Text {
        let pieces = template.components(separatedBy: iconToken)
        guard let buttonSymbol, pieces.count == 2 else {
            return Text(pieces.joined())
        }
        let icon = Text(Image(systemName: buttonSymbol)).foregroundStyle(Color.accentColor).bold()
        return Text("\(pieces[0])\(icon)\(pieces[1])")
    }

    var body: some View {
        VStack(spacing: 8) {
            Self.text(Self.startText(isAutoModeEnabled: isAutoModeEnabled, mode: mode), buttonSymbol: isAutoModeEnabled ? nil : mode.howToStartButtonSymbol)
                .font(.callout)
            Self.text(Self.microphoneText, buttonSymbol: "mic")
                .font(.callout)
            Self.text(Self.historyText, buttonSymbol: "clock.arrow.circlepath")
                .font(.callout)
            Self.text(Self.languageText, buttonSymbol: nil)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 460)
        .padding(.horizontal, 24)
    }
}
