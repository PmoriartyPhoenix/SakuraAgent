import SwiftUI

/// The toolbar button that opens the keyword-graph window. While
/// `hasUnseenResults` is true it turns the accent color and pulses, so
/// finished results are noticeable without anything opening on its own.
struct SearchGraphToolbarButton: View {
    /// Greyed out and disabled while there is no graph to show.
    let isAvailable: Bool
    let hasUnseenResults: Bool
    let toggleInspector: () -> Void

    var body: some View {
        Button(action: toggleInspector) {
            Label(String(localized: "Search Graph"), systemImage: "point.3.connected.trianglepath.dotted")
                .foregroundStyle(isAvailable ? Color.accentColor : Color.secondary)
                .symbolEffect(.pulse, options: .repeating, isActive: hasUnseenResults)
        }
        .disabled(!isAvailable)
        .accessibilityLabel(hasUnseenResults
            ? String(localized: "Open search graph window — new search results available")
            : String(localized: "Open search graph window"))
    }
}
