import Foundation
import AVFoundation

nonisolated enum MicrophoneCaptureError: Error, Equatable {
    case permissionDenied
    case noInputDevice
    case couldNotStart
}

/// Where audio comes from. The live microphone is one source; tests and "analyse an audio file"
/// can supply another.
nonisolated protocol AudioSampleSource: Sendable {
    /// Starts capturing and returns the sample rate with a stream of mono sample blocks.
    func start() async throws -> (sampleRate: Double, samples: AsyncStream<[Float]>)
    func stop()
}

/// The Mac's microphone through `AVAudioEngine`. Asks for permission the first time. This is the one
/// piece of the audio engine that needs real hardware, so it only moves samples and does no analysis.
nonisolated final class MicrophoneCapture: AudioSampleSource, @unchecked Sendable {
    private let engine = AVAudioEngine()
    private var isRunning = false

    init() {}

    /// Whether the app may use the microphone now, asking the user when it has not been asked yet.
    static func requestPermission() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .audio)
        default: return false
        }
    }

    func start() async throws -> (sampleRate: Double, samples: AsyncStream<[Float]>) {
        guard await Self.requestPermission() else { throw MicrophoneCaptureError.permissionDenied }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw MicrophoneCaptureError.noInputDevice }

        let (stream, continuation) = AsyncStream<[Float]>.makeStream(bufferingPolicy: .bufferingNewest(64))
        // This block runs on the audio thread, so it only copies the first channel and hands it on.
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            guard let channel = buffer.floatChannelData?[0] else { return }
            continuation.yield(Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))))
        }
        continuation.onTermination = { [weak self] _ in self?.stop() }
        do {
            engine.prepare()
            try engine.start()
            isRunning = true
        } catch {
            input.removeTap(onBus: 0)
            continuation.finish()
            throw MicrophoneCaptureError.couldNotStart
        }
        return (format.sampleRate, stream)
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }
}
