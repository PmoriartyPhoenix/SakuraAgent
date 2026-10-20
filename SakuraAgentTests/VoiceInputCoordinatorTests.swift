import Testing
import Foundation
@testable import SakuraAgent

@MainActor
struct VoiceInputCoordinatorTests {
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
        // buffered — give the MainActor queue enough ticks to drain all of
        // them rather than just the first.
        try? await Task.sleep(for: .milliseconds(100))

        #expect(received == ["hello", "hello there", "hello there!"])
    }

    @Test func existingDraftTextIsKeptAsAPrefixRatherThanOverwritten() async {
        let engine = FakeSpeechRecognitionEngine(startBehavior: .succeed(events: [.finalResult("world")]))
        let coordinator = VoiceInputCoordinator(engine: engine)

        var received: [String] = []
        await coordinator.toggleListening(language: .english, basePrefix: "hello") { text in
            received.append(text)
        }
        try? await Task.sleep(for: .milliseconds(20))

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

    @Test func stopListeningWhileIdleIsANoOp() {
        let engine = FakeSpeechRecognitionEngine()
        let coordinator = VoiceInputCoordinator(engine: engine)

        coordinator.stopListening()

        #expect(coordinator.state == .idle)
        #expect(engine.stopRecognitionCallCount == 1)
    }
}
