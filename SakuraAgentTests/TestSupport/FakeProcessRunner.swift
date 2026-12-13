import Foundation
@testable import SakuraAgent

/// A `ProcessRunner` that never touches the real system: it records every
/// invocation and yields a canned sequence of output lines.
///
/// Records synchronously under a lock rather than hopping through an actor —
/// an earlier `actor`-based version recorded invocations via a fire-and-forget
/// `Task`, which raced against the test's own read of `invocations` (two
/// independently-scheduled actor hops with no ordering guarantee), causing
/// intermittent crashes in the test runner.
final class FakeProcessRunner: ProcessRunner, @unchecked Sendable {
    struct Invocation: Equatable {
        let executableURL: URL
        let arguments: [String]
    }

    private let lock = NSLock()
    private var _invocations: [Invocation] = []
    var invocations: [Invocation] {
        lock.lock()
        defer { lock.unlock() }
        return _invocations
    }

    let linesToYield: [String]
    /// When true, the returned stream never finishes on its own — only
    /// consumer cancellation ends it. Used to test the Cancel button without
    /// a real long-running process.
    let hangsUntilCancelled: Bool

    init(linesToYield: [String] = [], hangsUntilCancelled: Bool = false) {
        self.linesToYield = linesToYield
        self.hangsUntilCancelled = hangsUntilCancelled
    }

    private var _lastEnvironment: [String: String]?
    /// The environment passed with the most recent run that supplied one.
    var lastEnvironment: [String: String]? {
        lock.lock()
        defer { lock.unlock() }
        return _lastEnvironment
    }

    func run(executableURL: URL, arguments: [String], environment: [String: String]?) -> AsyncStream<ProcessOutputLine> {
        lock.lock()
        _lastEnvironment = environment
        lock.unlock()
        return run(executableURL: executableURL, arguments: arguments)
    }

    func run(executableURL: URL, arguments: [String]) -> AsyncStream<ProcessOutputLine> {
        lock.lock()
        _invocations.append(Invocation(executableURL: executableURL, arguments: arguments))
        lock.unlock()

        return AsyncStream { continuation in
            for line in linesToYield {
                continuation.yield(ProcessOutputLine(stream: .standardOutput, text: line))
            }
            if !hangsUntilCancelled {
                continuation.finish()
            }
        }
    }
}
