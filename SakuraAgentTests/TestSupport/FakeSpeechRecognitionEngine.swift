import Foundation
@testable import SakuraAgent

/// A `SpeechRecognitionEngine` that never touches the microphone or the
/// Speech framework: it hands back a canned authorization status and a
/// canned sequence of events, and records which locale it was asked to
/// recognize.
final class FakeSpeechRecognitionEngine: SpeechRecognitionEngine, @unchecked Sendable {
    enum StartBehavior {
        case succeed(events: [SpeechRecognitionEvent])
        case fail
    }

    private let lock = NSLock()
    private var _requestedLocales: [Locale] = []
    var requestedLocales: [Locale] {
        lock.lock()
        defer { lock.unlock() }
        return _requestedLocales
    }

    private var _stopRecognitionCallCount = 0
    var stopRecognitionCallCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return _stopRecognitionCallCount
    }

    let authorizationStatus: SpeechAuthorizationStatus
    let startBehavior: StartBehavior

    init(authorizationStatus: SpeechAuthorizationStatus = .authorized, startBehavior: StartBehavior = .succeed(events: [])) {
        self.authorizationStatus = authorizationStatus
        self.startBehavior = startBehavior
    }

    func requestAuthorization() async -> SpeechAuthorizationStatus {
        authorizationStatus
    }

    func startRecognition(locale: Locale) throws -> AsyncThrowingStream<SpeechRecognitionEvent, Error> {
        lock.lock()
        _requestedLocales.append(locale)
        lock.unlock()

        switch startBehavior {
        case .succeed(let events):
            return AsyncThrowingStream { continuation in
                for event in events {
                    continuation.yield(event)
                }
                continuation.finish()
            }
        case .fail:
            throw SpeechRecognitionError.recognizerUnavailable
        }
    }

    func stopRecognition() {
        lock.lock()
        _stopRecognitionCallCount += 1
        lock.unlock()
    }
}
