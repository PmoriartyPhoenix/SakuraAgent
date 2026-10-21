import Foundation
import Observation

/// Where voice input currently stands. Drives the mic button's appearance
/// and any inline message shown near it.
nonisolated enum VoiceInputState: Equatable, Sendable {
    case idle
    case requestingPermission
    case listening
    case permissionDenied
    case unavailable
    case failed(message: String)
}

/// Drives dictation end to end: requests microphone/speech permission, picks
/// the recognition locale from the app's current language (English or
/// Japanese — the plan's "voice input in both languages"), and streams the
/// live transcript back to the caller so it can be shown in the compose bar
/// as the user speaks. `SpeechRecognitionEngine` is the only OS-facing
/// dependency, so this type is fully testable without real audio hardware.
@MainActor
@Observable
final class VoiceInputCoordinator {
    private(set) var state: VoiceInputState = .idle
    /// The live combined (prefix + recognized) transcript, for the
    /// dictation window to display without needing its own copy of
    /// `onTranscriptUpdate`'s callback chain.
    private(set) var transcript: String = ""
    /// Normalized (0...1) microphone input level from the most recent audio
    /// buffer, for the dictation window's waveform.
    private(set) var audioLevel: Float = 0

    private let engine: any SpeechRecognitionEngine
    private let localeForLanguage: (SupportedLanguage) -> Locale
    private var recognitionTask: Task<Void, Never>?

    init(
        engine: any SpeechRecognitionEngine,
        localeForLanguage: @escaping (SupportedLanguage) -> Locale = VoiceInputCoordinator.defaultLocale
    ) {
        self.engine = engine
        self.localeForLanguage = localeForLanguage
    }

    nonisolated static func defaultLocale(for language: SupportedLanguage) -> Locale {
        switch language {
        case .english: return Locale(identifier: "en-US")
        case .japanese: return Locale(identifier: "ja-JP")
        }
    }

    var isListening: Bool { state == .listening }

    /// Starts listening if idle, stops if already listening — the mic
    /// button's single action. `basePrefix` is whatever the user had already
    /// typed before starting dictation, so speaking appends to a draft
    /// rather than erasing it; `onTranscriptUpdate` is called with the
    /// combined text on every partial and final result, live as the user
    /// speaks.
    func toggleListening(
        language: SupportedLanguage,
        basePrefix: String,
        onTranscriptUpdate: @escaping (String) -> Void
    ) async {
        if state == .listening {
            stopListening()
            return
        }
        await startListening(language: language, basePrefix: basePrefix, onTranscriptUpdate: onTranscriptUpdate)
    }

    private func startListening(
        language: SupportedLanguage,
        basePrefix: String,
        onTranscriptUpdate: @escaping (String) -> Void
    ) async {
        state = .requestingPermission
        transcript = ""
        audioLevel = 0
        guard await engine.requestAuthorization() == .authorized else {
            state = .permissionDenied
            return
        }

        let trimmedPrefix = basePrefix.trimmingCharacters(in: .whitespacesAndNewlines)
        func combined(_ transcript: String) -> String {
            trimmedPrefix.isEmpty ? transcript : "\(trimmedPrefix) \(transcript)"
        }

        do {
            let events = try engine.startRecognition(locale: localeForLanguage(language))
            state = .listening
            recognitionTask = Task { [weak self] in
                do {
                    for try await event in events {
                        switch event {
                        case .partialResult(let text), .finalResult(let text):
                            let combinedText = combined(text)
                            self?.transcript = combinedText
                            onTranscriptUpdate(combinedText)
                        case .audioLevel(let level):
                            self?.audioLevel = level
                        }
                    }
                    if self?.state == .listening {
                        self?.state = .idle
                    }
                } catch {
                    self?.state = .failed(message: String(describing: error))
                }
            }
        } catch {
            state = .unavailable
        }
    }

    func stopListening() {
        engine.stopRecognition()
        recognitionTask?.cancel()
        recognitionTask = nil
        audioLevel = 0
        if state == .listening {
            state = .idle
        }
    }
}
