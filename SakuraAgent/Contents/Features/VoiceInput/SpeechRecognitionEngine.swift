import Foundation

nonisolated enum SpeechAuthorizationStatus: Sendable, Equatable {
    case authorized
    case denied
    case restricted
    case notDetermined
}

nonisolated enum SpeechRecognitionEvent: Sendable, Equatable {
    /// An in-progress transcription that may still change as more audio
    /// arrives.
    case partialResult(String)
    /// The recognizer's best final transcription for this recognition
    /// session — the stream finishes after this.
    case finalResult(String)
    /// Normalized (0...1) microphone input level for the most recent audio
    /// buffer — drives the dictation window's waveform. Emitted far more
    /// often than transcription results (once per audio buffer, ~20-30ms),
    /// never terminal.
    case audioLevel(Float)
}

nonisolated enum SpeechRecognitionError: Error, Equatable {
    case recognizerUnavailable
}

/// Narrow seam for "listen to the microphone and transcribe speech in a
/// given locale" so `VoiceInputCoordinator` is testable without real audio
/// hardware or the Speech framework's permission prompts.
nonisolated protocol SpeechRecognitionEngine: Sendable {
    func requestAuthorization() async -> SpeechAuthorizationStatus
    /// Starts listening and returns a stream of partial/final transcription
    /// events. Throws `SpeechRecognitionError.recognizerUnavailable` if no
    /// recognizer supports `locale` or the device has no recognizer at all
    /// (for example, no network and the locale needs server-based
    /// recognition). The stream finishes on its own after a `.finalResult`,
    /// or early if `stopRecognition()` is called.
    func startRecognition(locale: Locale) throws -> AsyncThrowingStream<SpeechRecognitionEvent, Error>
    func stopRecognition()
}
