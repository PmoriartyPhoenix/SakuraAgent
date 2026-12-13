import Foundation

/// Remembers which loopback port this user's built-in Ollama settled on.
nonisolated enum EmbeddedOllamaPortStore {
    static let defaultsKey = "SakuraAgent.EmbeddedOllamaPort"
    /// Ports are always chosen inside this range.
    static let portRange = 40_000..<60_000

    /// The saved port, or `nil` when none was saved (or it is out of range).
    static func persistedPort(defaults: UserDefaults = .standard) -> Int? {
        let stored = defaults.integer(forKey: defaultsKey)
        return portRange.contains(stored) ? stored : nil
    }

    static func persist(_ port: Int, defaults: UserDefaults = .standard) {
        defaults.set(port, forKey: defaultsKey)
    }
}

/// Picks the loopback port for the built-in Ollama. Starts from the user's
/// preferred port (their saved one, else one derived from their user ID); if
/// something else already owns it, adds 1,000 and tries again, wrapping inside
/// the allowed range, until a free one is found. The winner is saved so the
/// address stays stable between launches.
///
/// Must run once at launch, before any Ollama client is created: every client
/// reads the address from `OllamaServerSettingsStore`, which reads the saved port.
nonisolated struct EmbeddedOllamaPortSelector {
    /// How far each retry moves the port.
    static let retryStep = 1_000

    private let userID: UInt32
    private let defaults: UserDefaults
    private let maxAttempts: Int
    private let isPortFree: @Sendable (Int) -> Bool
    private let isOllamaAnswering: @Sendable (Int) -> Bool

    init(
        userID: UInt32 = getuid(),
        defaults: UserDefaults = .standard,
        maxAttempts: Int = 15,
        isPortFree: @escaping @Sendable (Int) -> Bool = EmbeddedOllamaPortSelector.systemIsPortFree,
        isOllamaAnswering: @escaping @Sendable (Int) -> Bool = EmbeddedOllamaPortSelector.systemIsOllamaAnswering
    ) {
        self.userID = userID
        self.defaults = defaults
        self.maxAttempts = maxAttempts
        self.isPortFree = isPortFree
        self.isOllamaAnswering = isOllamaAnswering
    }

    /// The port derived from the user ID alone.
    var basePort: Int { EmbeddedOllamaPaths.basePort(forUserID: userID) }

    /// The ports to try, in order: the saved port first (if any), then the
    /// base port stepped up by 1,000 each time.
    func candidatePorts() -> [Int] {
        let range = EmbeddedOllamaPortStore.portRange
        let baseOffset = basePort - range.lowerBound
        var candidates: [Int] = []
        if let saved = EmbeddedOllamaPortStore.persistedPort(defaults: defaults) { candidates.append(saved) }
        for attempt in 0..<maxAttempts {
            let port = range.lowerBound + (baseOffset + attempt * Self.retryStep) % range.count
            if !candidates.contains(port) { candidates.append(port) }
        }
        return candidates
    }

    /// Chooses, saves and returns the port to use.
    @discardableResult
    func selectAndPersistPort() -> Int {
        let saved = EmbeddedOllamaPortStore.persistedPort(defaults: defaults)
        let candidates = candidatePorts()
        var chosen = candidates[0]
        for port in candidates {
            if isPortFree(port) { chosen = port; break }
            // Our own server left running by an earlier launch (for example
            // after a force-quit) is reused instead of being skipped.
            if port == saved, isOllamaAnswering(port) { chosen = port; break }
        }
        EmbeddedOllamaPortStore.persist(chosen, defaults: defaults)
        return chosen
    }

    // MARK: - Real checks

    /// `true` when nothing is bound to the port on this Mac. Deliberately
    /// without `SO_REUSEADDR`, so a listener on any address blocks it.
    static func systemIsPortFree(_ port: Int) -> Bool {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(port).bigEndian
        address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return result == 0
    }

    /// `true` when an Ollama server answers `/api/version` on the port. Blocks
    /// for at most about two seconds, and only runs when the port is taken.
    static func systemIsOllamaAnswering(_ port: Int) -> Bool {
        guard let url = URL(string: "http://127.0.0.1:\(port)/api/version") else { return false }
        var request = URLRequest(url: url)
        request.timeoutInterval = 1.5
        let finished = DispatchSemaphore(value: 0)
        let answered = AnswerFlag()
        URLSession.shared.dataTask(with: request) { _, response, _ in
            answered.set((response as? HTTPURLResponse)?.statusCode == 200)
            finished.signal()
        }.resume()
        _ = finished.wait(timeout: .now() + 2)
        return answered.value
    }
}

private nonisolated final class AnswerFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = false
    var value: Bool { lock.lock(); defer { lock.unlock() }; return stored }
    func set(_ newValue: Bool) { lock.lock(); stored = newValue; lock.unlock() }
}
