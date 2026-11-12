import SwiftUI

/// The toolbar button that toggles the keyword-graph inspector. While
/// `hasUnseenResults` is true it turns the accent color and pulses, so
/// finished results are noticeable without anything opening on its own.
struct SearchGraphToolbarButton: View {
    let hasUnseenResults: Bool
    let toggleInspector: () -> Void

    var body: some View {
        Button(action: toggleInspector) {
            Label(String(localized: "Search Graph"), systemImage: "point.3.connected.trianglepath.dotted")
                .foregroundStyle(hasUnseenResults ? Color.accentColor : Color.primary)
                .symbolEffect(.pulse, options: .repeating, isActive: hasUnseenResults)
        }
        .accessibilityLabel(hasUnseenResults
            ? String(localized: "Toggle search graph inspector — new search results available")
            : String(localized: "Toggle search graph inspector"))
    }
}
