import Foundation

/// Downloads a model into the active Ollama server and reports real progress.
/// A protocol so `AllowlistedCommandRunner` is tested without a server.
nonisolated protocol ModelPulling: Sendable {
    /// Streams human-readable lines; lines about a download carry the overall
    /// `fraction` (0...1). The stream finishes when the pull ends or is cancelled.
    func pull(modelName: String) -> AsyncStream<ProcessOutputLine>
}

/// One progress message from Ollama's `/api/pull` stream (one JSON object per line).
nonisolated struct ModelPullEvent: Decodable, Equatable, Sendable {
    let status: String?
    let digest: String?
    let total: Int64?
    let completed: Int64?
    let error: String?

    static func parse(_ line: String) -> ModelPullEvent? {
        try? JSONDecoder().decode(ModelPullEvent.self, from: Data(line.utf8))
    }
}

/// Turns pull events into console lines and one overall fraction. A model is
/// several files ("layers") downloaded side by side; the overall fraction is
/// the bytes received across all of them over their total bytes.
nonisolated struct ModelPullProgressTracker: Sendable {
    private var layerBytes: [String: (completed: Int64, total: Int64)] = [:]
    private var lastReportedPercent: [String: Int] = [:]
    private var lastStatus: String?

    /// The bytes received over total bytes, across every layer seen so far.
    var overallFraction: Double? {
        let total = layerBytes.values.reduce(Int64(0)) { $0 + $1.total }
        guard total > 0 else { return nil }
        let completed = layerBytes.values.reduce(Int64(0)) { $0 + min($1.completed, $1.total) }
        return min(1, Double(completed) / Double(total))
    }

    /// The lines to show for one event (none when nothing visible changed).
    mutating func consume(_ event: ModelPullEvent) -> [ProcessOutputLine] {
        if let error = event.error {
            return [ProcessOutputLine(stream: .standardError, text: error)]
        }
        if let digest = event.digest, let total = event.total, total > 0 {
            let completed = min(event.completed ?? 0, total)
            layerBytes[digest] = (completed, total)
            let percent = Int(Double(completed) / Double(total) * 100)
            // One line per whole percent per layer keeps the console readable.
            guard lastReportedPercent[digest] != percent else { return [] }
            lastReportedPercent[digest] = percent
            let shortName = digest.split(separator: ":").last.map { String($0.prefix(12)) } ?? digest
            let text = "pulling \(shortName): \(percent)% (\(Self.size(completed)) of \(Self.size(total)))"
            return [ProcessOutputLine(stream: .standardOutput, text: text, fraction: overallFraction)]
        }
        guard let status = event.status, status != lastStatus else { return [] }
        lastStatus = status
        // "success" is the server saying the whole model is in place.
        return [ProcessOutputLine(stream: .standardOutput, text: status, fraction: status == "success" ? 1 : overallFraction)]
    }

    private static func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

/// The real puller: `POST /api/pull` on the active server, which streams exact
/// byte counts per layer. Needs no `ollama` program, so it works the same for
/// the built-in server and an external one.
nonisolated struct OllamaAPIModelPuller: ModelPulling {
    private let baseURL: @Sendable () -> URL
    private let session: URLSession

    init(baseURL: @escaping @Sendable () -> URL = { OllamaServerSettingsStore().baseURL }, session: URLSession = OllamaAPIModelPuller.makeSession()) {
        self.baseURL = baseURL
        self.session = session
    }

    func pull(modelName: String) -> AsyncStream<ProcessOutputLine> {
        AsyncStream { continuation in
            let task = Task {
                var tracker = ModelPullProgressTracker()
                do {
                    var request = URLRequest(url: baseURL().appendingPathComponent("api/pull"))
                    request.httpMethod = "POST"
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.httpBody = try JSONEncoder().encode(["model": modelName])
                    let (bytes, response) = try await session.bytes(for: request)
                    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                        continuation.yield(ProcessOutputLine(stream: .standardError, text: "Ollama refused the download of \(modelName)"))
                        continuation.finish()
                        return
                    }
                    for try await line in bytes.lines {
                        guard let event = ModelPullEvent.parse(line) else { continue }
                        for output in tracker.consume(event) { continuation.yield(output) }
                    }
                } catch is CancellationError {
                    // The caller stopped listening; nothing more to say.
                } catch {
                    continuation.yield(ProcessOutputLine(stream: .standardError, text: "Download of \(modelName) failed: \(error.localizedDescription)"))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Long-lived: a model can take a long time, and the server streams while it works.
    private static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 600
        configuration.timeoutIntervalForResource = 24 * 60 * 60
        return URLSession(configuration: configuration)
    }
}
