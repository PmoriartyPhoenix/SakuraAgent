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
///
/// ## Mid-utterance language switching
///
/// `SFSpeechRecognizer` is locked to one locale for an entire recognition
/// task, and only offers a natural restart point (`isFinal`) after a real
/// pause (roughly a second-plus of silence) — a sentence spoken in one
/// breath that switches between English and Japanese (e.g. "Hello hello
/// hello konnichiwa") never hits that boundary, so the wrong-locale
/// recognizer stays active for the whole utterance and never produces real
/// Japanese script to detect a switch from after the fact.
///
/// Instead, this watches each `SFTranscriptionSegment`'s `confidence` as it
/// streams in. A sustained run of low-confidence segments — the acoustic
/// model not matching what it's hearing — is treated as "probably the
/// other language now": the current recognition task is torn down and a
/// new one started in the alternate locale (`en-US`/`ja-JP`, the only two
/// this app supports), replaying a short rolling buffer of recent audio
/// into the new request first so the words that triggered the switch
/// aren't lost. This is a heuristic, not a real language-ID signal —
/// ordinary hesitations, background noise, or an unusual word can also
/// produce low confidence, which would restart the session unnecessarily.
/// `lowConfidenceThreshold`/`requiredConsecutiveLowConfidenceSegments`/
/// `rollingBufferDuration`/`switchCooldown` below are the tuning knobs.
final class SFSpeechRecognitionEngine: SpeechRecognitionEngine, @unchecked Sendable {
    private let audioEngine = AVAudioEngine()
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    private var currentLocale = Locale(identifier: "en-US")
    /// Text already committed from a prior locale's recognition task in
    /// this same session, excluding whatever low-confidence trailing words
    /// triggered the most recent switch (those get re-recognized from the
    /// replayed rolling buffer instead, so they aren't duplicated).
    private var lockedTranscript = ""
    private var seenSegmentCount = 0
    private var lowConfidenceStreak = 0
    private var lastSwitchDate: Date?
    /// Incremented every time a new recognition task starts; captured by
    /// each task's completion closure so a stale callback from a task we
    /// already tore down (cancellation is asynchronous) can recognize
    /// itself as outdated and no-op instead of corrupting the new task's
    /// `lockedTranscript`/output.
    private var generation = 0
    private var recentAudioBuffers: [AVAudioPCMBuffer] = []
    private var recordingFormat: AVAudioFormat?

    /// Below this, a segment's recognition is considered unreliable enough
    /// to count toward a possible language mismatch.
    private static let lowConfidenceThreshold: Float = 0.3
    /// How many such segments in a row before actually switching locale —
    /// more than one so an isolated mumbled word doesn't trigger a restart.
    private static let requiredConsecutiveLowConfidenceSegments = 2
    /// How much recent audio to replay into the new locale's request after
    /// a switch, so the words that triggered it get a second, hopefully
    /// correct, recognition pass instead of being lost.
    private static let rollingBufferDuration: TimeInterval = 1.5
    /// Minimum time between switches, so a persistently noisy signal (not
    /// an actual language change) can't thrash back and forth indefinitely.
    private static let switchCooldown: TimeInterval = 1.0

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
        currentLocale = locale
        lockedTranscript = ""
        recentAudioBuffers = []
        lastSwitchDate = nil

        // `AsyncThrowingStream.init(_:)`'s build closure runs synchronously
        // before `init` returns, so capturing `continuation` into a local
        // this way — rather than building the stream around the whole
        // function body — lets the tap closure below yield `.audioLevel`
        // events while `try audioEngine.start()` still throws synchronously
        // out of this function (preserves `VoiceInputCoordinator`'s
        // existing `catch { state = .unavailable }` path for a start
        // failure, instead of only surfacing it later as a stream failure).
        var continuationBox: AsyncThrowingStream<SpeechRecognitionEvent, Error>.Continuation?
        let stream = AsyncThrowingStream<SpeechRecognitionEvent, Error> { continuationBox = $0 }
        guard let continuation = continuationBox else {
            throw SpeechRecognitionError.recognizerUnavailable
        }

        // `installAudioTap` (not the deprecated `installTap`) hands back a
        // read-only `AVReadOnlyAudioPCMBuffer`, which
        // `SFSpeechAudioBufferRecognitionRequest.append(_:)` can't accept
        // directly — there's no high-level conversion between the two, so
        // `convertToPCMBuffer(_:format:)` below copies its raw
        // `AudioBufferList` into a fresh `AVAudioPCMBuffer`, the same
        // low-level technique `copyBuffer(_:)` already uses for the rolling
        // buffer. Installed once for the whole session — a locale switch
        // only swaps the recognizer/request/task below, never reinstalls
        // this, so there's no audio gap at the switch point.
        let inputNode = audioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        self.recordingFormat = recordingFormat
        try inputNode.installAudioTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { [weak self] buffer, _ in
            guard let self, let pcmBuffer = Self.convertToPCMBuffer(buffer, format: recordingFormat) else { return }
            self.request?.append(pcmBuffer)
            self.appendToRollingBuffer(pcmBuffer)
            continuation.yield(.audioLevel(Self.normalizedLevel(for: pcmBuffer)))
        }

        audioEngine.prepare()
        try audioEngine.start()

        try startRecognitionTask(locale: locale, continuation: continuation)

        continuation.onTermination = { [weak self] _ in
            self?.teardownAudio()
        }

        return stream
    }

    private func startRecognitionTask(
        locale: Locale,
        continuation: AsyncThrowingStream<SpeechRecognitionEvent, Error>.Continuation
    ) throws {
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else {
            throw SpeechRecognitionError.recognizerUnavailable
        }
        self.recognizer = recognizer
        currentLocale = locale
        seenSegmentCount = 0
        lowConfidenceStreak = 0
        generation += 1
        let thisGeneration = generation

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        for buffer in recentAudioBuffers {
            request.append(buffer)
        }
        self.request = request

        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self, self.generation == thisGeneration else { return }
            if let result {
                if self.shouldSwitchLocale(after: result) {
                    self.switchLocale(after: result, continuation: continuation)
                    return
                }

                let text = result.bestTranscription.formattedString
                let combinedText = self.lockedTranscript.isEmpty ? text : "\(self.lockedTranscript) \(text)"
                continuation.yield(result.isFinal ? .finalResult(combinedText) : .partialResult(combinedText))
                if result.isFinal {
                    self.teardownAudio()
                    continuation.finish()
                }
            }
            if let error {
                self.teardownAudio()
                continuation.finish(throwing: error)
            }
        }
    }

    /// Tracks newly-seen segments (`SFTranscription.segments` only grows
    /// within one task, so re-scanning from `seenSegmentCount` avoids
    /// double-counting ones already evaluated on a previous partial
    /// result) and reports whether the low-confidence streak has reached
    /// the threshold. Also enforces `switchCooldown` so a switch that just
    /// happened can't immediately trigger another.
    private func shouldSwitchLocale(after result: SFSpeechRecognitionResult) -> Bool {
        let segments = result.bestTranscription.segments
        guard segments.count > seenSegmentCount else { return false }
        let newSegments = segments[seenSegmentCount...]
        seenSegmentCount = segments.count

        for segment in newSegments {
            if segment.confidence < Self.lowConfidenceThreshold {
                lowConfidenceStreak += 1
            } else {
                lowConfidenceStreak = 0
            }
        }

        guard lowConfidenceStreak >= Self.requiredConsecutiveLowConfidenceSegments else { return false }
        if let lastSwitchDate, Date().timeIntervalSince(lastSwitchDate) < Self.switchCooldown {
            return false
        }
        return true
    }

    /// Locks in everything recognized so far *except* the trailing
    /// low-confidence segments that triggered this switch — their audio is
    /// still in `recentAudioBuffers` and is about to be replayed into the
    /// new locale's request, so keeping the old (likely wrong) text here
    /// too would duplicate those words.
    private func switchLocale(
        after result: SFSpeechRecognitionResult,
        continuation: AsyncThrowingStream<SpeechRecognitionEvent, Error>.Continuation
    ) {
        let segments = result.bestTranscription.segments
        let confirmedSegments = segments.dropLast(min(lowConfidenceStreak, segments.count))
        let confirmedText = confirmedSegments.map(\.substring).joined(separator: " ")
        lockedTranscript = [lockedTranscript, confirmedText]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        lastSwitchDate = Date()

        recognitionTask?.cancel()
        recognitionTask = nil
        request?.endAudio()
        request = nil

        let nextLocale = Self.alternateLocale(for: currentLocale)
        do {
            try startRecognitionTask(locale: nextLocale, continuation: continuation)
        } catch {
            teardownAudio()
            continuation.finish(throwing: error)
        }
    }

    /// This app only ever recognizes English or Japanese
    /// (`VoiceInputCoordinator.defaultLocale`), so "the other one" is
    /// unambiguous without threading a full locale list through here.
    private static func alternateLocale(for locale: Locale) -> Locale {
        locale.identifier.hasPrefix("ja") ? Locale(identifier: "en-US") : Locale(identifier: "ja-JP")
    }

    private func appendToRollingBuffer(_ buffer: AVAudioPCMBuffer) {
        guard let copy = Self.copyBuffer(buffer) else { return }
        recentAudioBuffers.append(copy)
        guard let recordingFormat, recordingFormat.sampleRate > 0, buffer.frameLength > 0 else { return }
        let framesPerBuffer = Double(buffer.frameLength)
        let maxBufferCount = max(Int(Self.rollingBufferDuration * recordingFormat.sampleRate / framesPerBuffer), 1)
        if recentAudioBuffers.count > maxBufferCount {
            recentAudioBuffers.removeFirst(recentAudioBuffers.count - maxBufferCount)
        }
    }

    /// `installAudioTap`'s `AVReadOnlyAudioPCMBuffer` has no high-level
    /// conversion to the `AVAudioPCMBuffer` that
    /// `SFSpeechAudioBufferRecognitionRequest.append(_:)` requires, so this
    /// copies the underlying `AudioBufferList` channel-by-channel into a
    /// freshly allocated mutable buffer instead.
    private static func convertToPCMBuffer(_ buffer: AVReadOnlyAudioPCMBuffer, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        buffer.withUnsafeAudioBufferList { sourceList -> AVAudioPCMBuffer? in
            let sourceBuffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: sourceList))
            let bytesPerFrame = format.streamDescription.pointee.mBytesPerFrame
            guard let firstBuffer = sourceBuffers.first, bytesPerFrame > 0 else { return nil }
            let frameCount = AVAudioFrameCount(firstBuffer.mDataByteSize) / bytesPerFrame
            guard let pcmBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else { return nil }
            pcmBuffer.frameLength = frameCount
            let destinationBuffers = UnsafeMutableAudioBufferListPointer(pcmBuffer.mutableAudioBufferList)
            for (source, destination) in zip(sourceBuffers, destinationBuffers) {
                guard let sourceData = source.mData, let destinationData = destination.mData else { continue }
                memcpy(destinationData, sourceData, Int(source.mDataByteSize))
            }
            return pcmBuffer
        }
    }

    /// `AVAudioEngine` may reuse/recycle the buffer object passed to the
    /// tap closure once it returns, so holding onto it directly for later
    /// replay isn't safe — this makes an independent deep copy.
    private static func copyBuffer(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameCapacity) else { return nil }
        copy.frameLength = buffer.frameLength
        guard let source = buffer.floatChannelData, let destination = copy.floatChannelData else { return copy }
        let channelCount = Int(buffer.format.channelCount)
        let frameCount = Int(buffer.frameLength)
        for channel in 0..<channelCount {
            destination[channel].update(from: source[channel], count: frameCount)
        }
        return copy
    }

    /// Root-mean-square of the buffer's first channel, scaled into a 0...1
    /// range that's actually usable for a waveform meter — normalized-float
    /// PCM speech typically sits well under 0.1 RMS, which would otherwise
    /// read as a flat line. The `×8` scale factor is a visual approximation,
    /// not a calibrated loudness measurement.
    private static func normalizedLevel(for buffer: AVAudioPCMBuffer) -> Float {
        guard let channelData = buffer.floatChannelData else { return 0 }
        let frameLength = Int(buffer.frameLength)
        guard frameLength > 0 else { return 0 }
        let samples = channelData[0]
        var sumOfSquares: Float = 0
        for index in 0..<frameLength {
            let sample = samples[index]
            sumOfSquares += sample * sample
        }
        let rms = sqrt(sumOfSquares / Float(frameLength))
        return min(rms * 8, 1)
    }

    func stopRecognition() {
        generation += 1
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
        recentAudioBuffers = []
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
