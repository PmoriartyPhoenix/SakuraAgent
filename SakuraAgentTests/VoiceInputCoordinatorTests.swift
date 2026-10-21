import Testing
import Foundation
@testable import SakuraAgent

@MainActor
struct VoiceInputCoordinatorTests {
    /// `toggleListening` consumes its event stream from an unstructured
    /// `Task` (the coordinator's own `recognitionTask`, not exposed to
    /// callers) — a fixed `Task.sleep` racing that Task's MainActor-hop is
    /// inherently flaky under scheduler contention (same root cause fixed
    /// for `StartupCoordinatorTests`). Poll instead of guessing a delay.
    private func waitUntil(timeoutMilliseconds: Int = 2000, _ condition: () -> Bool) async {
        let attempts = timeoutMilliseconds / 5
        for _ in 0..<attempts {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    @Test func defaultLocaleMapsEnglishToEnUS() {
        #expect(VoiceInputCoordinator.defaultLocale(for: .english).identifier == "en-US")
    }

    @Test func defaultLocaleMapsJapaneseToJaJP() {
        #expect(VoiceInputCoordinator.defaultLocale(for: .japanese).identifier == "ja-JP")
    }

    @Test func startListeningRequestsTheLocaleMatchingTheGivenLanguage() async {
        let engine = FakeSpeechRecognitionEngine()
        let coordinator = VoiceInputCoordinator(engine: engine)

        await coordinator.toggleListening(language: .japanese, basePrefix: "") { _ in }

        #expect(engine.requestedLocales.first?.identifier == "ja-JP")
    }

    @Test func partialAndFinalResultsAreForwardedLiveAsTheyArrive() async {
        let engine = FakeSpeechRecognitionEngine(startBehavior: .succeed(events: [
            .partialResult("hello"),
            .partialResult("hello there"),
            .finalResult("hello there!"),
        ]))
        let coordinator = VoiceInputCoordinator(engine: engine)

        var received: [String] = []
        await coordinator.toggleListening(language: .english, basePrefix: "") { text in
            received.append(text)
        }
        // The stream finishes synchronously inside the fake, but the
        // coordinator consumes it from a Task whose `for try await` loop
        // suspends once per element even though all three are already
        // buffered — wait for all of them to drain rather than just the
        // first.
        await waitUntil { received.count == 3 }

        #expect(received == ["hello", "hello there", "hello there!"])
    }

    @Test func existingDraftTextIsKeptAsAPrefixRatherThanOverwritten() async {
        let engine = FakeSpeechRecognitionEngine(startBehavior: .succeed(events: [.finalResult("world")]))
        let coordinator = VoiceInputCoordinator(engine: engine)

        var received: [String] = []
        await coordinator.toggleListening(language: .english, basePrefix: "hello") { text in
            received.append(text)
        }
        await waitUntil { received.count == 1 }

        #expect(received == ["hello world"])
    }

    @Test func toggleListeningTwiceStartsThenStops() async {
        let engine = FakeSpeechRecognitionEngine(startBehavior: .succeed(events: []))
        let coordinator = VoiceInputCoordinator(engine: engine)

        await coordinator.toggleListening(language: .english, basePrefix: "") { _ in }
        #expect(coordinator.isListening)

        await coordinator.toggleListening(language: .english, basePrefix: "") { _ in }

        #expect(!coordinator.isListening)
        #expect(engine.stopRecognitionCallCount == 1)
    }

    @Test func permissionDeniedSetsThePermissionDeniedState() async {
        let engine = FakeSpeechRecognitionEngine(authorizationStatus: .denied)
        let coordinator = VoiceInputCoordinator(engine: engine)

        await coordinator.toggleListening(language: .english, basePrefix: "") { _ in }

        #expect(coordinator.state == .permissionDenied)
        #expect(!coordinator.isListening)
    }

    @Test func unavailableRecognizerSetsTheUnavailableState() async {
        let engine = FakeSpeechRecognitionEngine(startBehavior: .fail)
        let coordinator = VoiceInputCoordinator(engine: engine)

        await coordinator.toggleListening(language: .english, basePrefix: "") { _ in }

        #expect(coordinator.state == .unavailable)
    }

    @Test func audioLevelEventsUpdateAudioLevelWithoutAffectingTheTranscript() async {
        let engine = FakeSpeechRecognitionEngine(startBehavior: .succeed(events: [
            .audioLevel(0.4),
            .partialResult("hello"),
            .audioLevel(0.7),
        ]))
        let coordinator = VoiceInputCoordinator(engine: engine)

        var received: [String] = []
        await coordinator.toggleListening(language: .english, basePrefix: "") { text in
            received.append(text)
        }
        await waitUntil { coordinator.audioLevel == 0.7 }

        #expect(received == ["hello"])
        #expect(coordinator.audioLevel == 0.7)
        #expect(coordinator.transcript == "hello")
    }

    @Test func stoppingListeningResetsAudioLevel() async {
        let engine = FakeSpeechRecognitionEngine(startBehavior: .succeed(events: [.audioLevel(0.5)]))
        let coordinator = VoiceInputCoordinator(engine: engine)

        await coordinator.toggleListening(language: .english, basePrefix: "") { _ in }
        await waitUntil { coordinator.audioLevel == 0.5 }
        #expect(coordinator.audioLevel == 0.5)

        coordinator.stopListening()

        #expect(coordinator.audioLevel == 0)
    }

    @Test func stopListeningWhileIdleIsANoOp() {
        let engine = FakeSpeechRecognitionEngine()
        let coordinator = VoiceInputCoordinator(engine: engine)

        coordinator.stopListening()

        #expect(coordinator.state == .idle)
        #expect(engine.stopRecognitionCallCount == 1)
    }
}
