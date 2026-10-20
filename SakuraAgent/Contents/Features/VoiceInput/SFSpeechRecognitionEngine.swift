import Foundation
import Speech
import AVFoundation

/// Real microphone + on-device/server speech recognition via `Speech` and
/// `AVFoundation` — no extra package, matching the rest of this app's
/// "built-in framework first" choices (`NaturalLanguage` for language
/// detection, `NSPanel` for the floating checklist). Deliberately left
/// untested, same as every other real OS/network client in this codebase
/// (`OllamaRouterInferenceClient`, `URLSessionOllamaHTTPTransport`, …): the
/// logic layer above it (`VoiceInputCoordinator`) is tested against a fake
/// conforming to `SpeechRecognitionEngine` instead.
final class SFSpeechRecognitionEngine: SpeechRecognitionEngine, @unchecked Sendable {
    private let audioEngine = AVAudioEngine()
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    func requestAuthorization() async -> SpeechAuthorizationStatus {
        let speechStatus = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
        guard speechStatus == .authorized else {
            return Self.map(speechStatus)
        }

        let microphoneGranted = await withCheckedContinuation { continuation in
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                continuation.resume(returning: granted)
            }
        }
        return microphoneGranted ? .authorized : .denied
    }

    func startRecognition(locale: Locale) throws -> AsyncThrowingStream<SpeechRecognitionEvent, Error> {
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else {
            throw SpeechRecognitionError.recognizerUnavailable
        }
        self.recognizer = recognizer

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        self.request = request

        // `installTap` (not the newer `installAudioTap`, deprecated macOS 27)
        // deliberately: the replacement hands back `AVReadOnlyAudioPCMBuffer`,
        // and `SFSpeechAudioBufferRecognitionRequest.append(_:)` only accepts
        // the older `AVAudioPCMBuffer` — there's no documented conversion
        // between the two, so switching would break feeding audio to the
        // recognizer entirely.
        let inputNode = audioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { buffer, _ in
            request.append(buffer)
        }

        audioEngine.prepare()
        try audioEngine.start()

        return AsyncThrowingStream { continuation in
            recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
                if let result {
                    let text = result.bestTranscription.formattedString
                    continuation.yield(result.isFinal ? .finalResult(text) : .partialResult(text))
                    if result.isFinal {
                        self?.teardownAudio()
                        continuation.finish()
                    }
                }
                if let error {
                    self?.teardownAudio()
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { [weak self] _ in
                self?.teardownAudio()
            }
        }
    }

    func stopRecognition() {
        request?.endAudio()
        teardownAudio()
    }

    private func teardownAudio() {
        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        recognitionTask?.cancel()
        recognitionTask = nil
        request = nil
    }

    private static func map(_ status: SFSpeechRecognizerAuthorizationStatus) -> SpeechAuthorizationStatus {
        switch status {
        case .authorized: return .authorized
        case .denied: return .denied
        case .restricted: return .restricted
        case .notDetermined: return .notDetermined
        @unknown default: return .denied
        }
    }
}
