import Foundation
@testable import SakuraAgent

/// A `ProcessRunner` that yields exactly the pre-tagged lines it's given —
/// unlike `FakeProcessRunner`, which always tags everything
/// `.standardOutput`. Needed for tests that care about stderr specifically
/// (for example `SympyAvailabilityChecker`, which treats any stderr line
/// as "import failed").
final class StreamTaggedFakeProcessRunner: ProcessRunner, @unchecked Sendable {
    private let lock = NSLock()
    private var _invocations: [[String]] = []
    var invocations: [[String]] {
        lock.lock()
        defer { lock.unlock() }
        return _invocations
    }

    let linesToYield: [ProcessOutputLine]

    init(linesToYield: [ProcessOutputLine] = []) {
        self.linesToYield = linesToYield
    }

    func run(executableURL: URL, arguments: [String]) -> AsyncStream<ProcessOutputLine> {
        lock.lock()
        _invocations.append(arguments)
        lock.unlock()

        return AsyncStream { continuation in
            for line in linesToYield {
                continuation.yield(line)
            }
            continuation.finish()
        }
    }
}
