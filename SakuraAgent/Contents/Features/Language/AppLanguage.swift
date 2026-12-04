import Foundation
import Observation
import SwiftUI

/// The language the app's own text (labels, buttons, tooltips, alerts) is shown in, which follows
/// the language preference (the toolbar picker, what the user writes, or what they ask the
/// assistant for). `nil` means no language has been chosen yet, so the system language applies.
///
/// It is `Observable`, and `appString(_:)` reads it, so any SwiftUI view body that builds a string
/// with `appString` re-runs when the language changes — the whole interface switches live without
/// rebuilding any view (which would reset its state).
nonisolated final class AppLanguage: Observable, @unchecked Sendable {
    static let shared = AppLanguage()

    private let registrar = ObservationRegistrar()
    private let lock = NSLock()
    private var storedLanguage: SupportedLanguage?

    var language: SupportedLanguage? {
        registrar.access(self, keyPath: \.language)
        return lock.withLock { storedLanguage }
    }

    func set(_ newLanguage: SupportedLanguage?) {
        guard lock.withLock({ storedLanguage }) != newLanguage else { return }
        registrar.withMutation(of: self, keyPath: \.language) {
            lock.withLock { storedLanguage = newLanguage }
        }
    }

    /// `resource` looked up in this instance's language, or in the system language when none is set.
    func localize(_ resource: LocalizedStringResource) -> String {
        var localized = resource
        if let language {
            localized.locale = Locale(identifier: language.rawValue)
        }
        return String(localized: localized)
    }
}

/// The app's replacement for `String(localized:)`: the same lookup, but in the app's chosen
/// language, and tracked by SwiftUI so views refresh when that language changes. The parameter is a
/// `LocalizedStringResource`, so Xcode still extracts the literal into the string catalog.
nonisolated func appString(_ resource: LocalizedStringResource) -> String {
    AppLanguage.shared.localize(resource)
}

/// Applies the app language to SwiftUI's own text lookups (`Text("…")`, `Label("…")`, `Button("…")`),
/// which read the environment locale rather than calling `appString`. Put on every window's root.
private struct InterfaceLocaleModifier: ViewModifier {
    func body(content: Content) -> some View {
        // Always the same modifier, only a different value: a conditional here would change the view's
        // structure when the language is first set and reset the state of everything inside it.
        let locale = AppLanguage.shared.language.map { Locale(identifier: $0.rawValue) } ?? Locale.current
        content.environment(\.locale, locale)
    }
}

extension View {
    /// Shows this view's text in the app's chosen language, updating live when it changes.
    func interfaceLocale() -> some View {
        modifier(InterfaceLocaleModifier())
    }
}
