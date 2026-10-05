import Foundation
@testable import SakuraAgent

/// A `ProcessRunner` whose output depends on the arguments it's called with,
/// for tests that need different commands to behave differently (for example
/// `UpdateChecker`, which runs `brew update` then `brew outdated ollama`).
/// Records synchronously under a lock — see `FakeProcessRunner` for why.
final class ScriptedProcessRunner: ProcessRunner, @unchecked Sendable {
    private let lock = NSLock()
    private var _invocations: [[String]] = []
    var invocations: [[String]] {
        lock.lock()
        defer { lock.unlock() }
        return _invocations
    }

    private let script: @Sendable ([String]) -> [String]

    init(script: @escaping @Sendable ([String]) -> [String]) {
        self.script = script
    }

    func run(executableURL: URL, arguments: [String]) -> AsyncStream<ProcessOutputLine> {
        lock.lock()
        _invocations.append(arguments)
        lock.unlock()

        return AsyncStream { continuation in
            for line in script(arguments) {
                continuation.yield(ProcessOutputLine(stream: .standardOutput, text: line))
            }
            continuation.finish()
        }
    }
}
