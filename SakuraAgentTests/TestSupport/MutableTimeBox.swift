import Foundation

/// A mutable time value tests can advance after capturing it in a
/// `@Sendable` closure (e.g. `WebSearchCoordinator`'s `now:` parameter).
/// Capturing a plain `var` directly and mutating it later is a Swift 6
/// strict-concurrency violation ("mutated after capture by sendable
/// closure") even when, as in these tests, the mutation only ever happens
/// sequentially within a single test body — wrapping it in a reference
/// type captured as a `let` sidesteps that check. `@unchecked Sendable`
/// because this is never actually accessed concurrently in practice.
final class MutableTimeBox: @unchecked Sendable {
    var value: Double

    init(_ value: Double) {
        self.value = value
    }
}
