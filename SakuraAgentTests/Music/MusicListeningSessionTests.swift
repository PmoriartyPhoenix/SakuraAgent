import Testing
import Foundation
@testable import SakuraAgent

/// A source that plays back generated sound once and ends.
private final class FakeSampleSource: AudioSampleSource, @unchecked Sendable {
    let sampleRate = 44100.0
    let samples: [Float]
    let failure: MicrophoneCaptureError?
    init(samples: [Float] = [], failure: MicrophoneCaptureError? = nil) {
        self.samples = samples
        self.failure = failure
    }
    func start() async throws -> (sampleRate: Double, samples: AsyncStream<[Float]>) {
        if let failure { throw failure }
        let all = samples
        let stream = AsyncStream<[Float]> { continuation in
            var index = 0
            while index < all.count {
                continuation.yield(Array(all[index..<min(index + 1024, all.count)]))
                index += 1024
            }
            continuation.finish()
        }
        return (sampleRate, stream)
    }
    func stop() {}
}

@MainActor
struct MusicListeningSessionTests {
    @Test func aSteadyNoteShowsOnTheMeterAndTuner() async {
        let audio = SyntheticAudio.tone(midis: [69.0], seconds: 1.5, amplitude: 0.4, harmonics: 3)
        let session = MusicListeningSession(source: FakeSampleSource(samples: audio))
        session.choice = .piano
        session.start()
        await session.waitUntilFinished()
        #expect(session.tunerReading?.soundingMidi == 69)
        #expect(abs(session.tunerReading?.centsOffset ?? 99) < 8)
        #expect(session.activeProfile.kind == .piano)
    }

    @Test func aMissingMicrophoneIsReported() async {
        let session = MusicListeningSession(source: FakeSampleSource(failure: .permissionDenied))
        session.start()
        await session.waitUntilFinished()
        #expect(session.status == .failed(.permissionDenied))
    }

    @Test func aManualChoiceSetsTheProfile() {
        let session = MusicListeningSession(source: FakeSampleSource())
        session.choice = .clarinet
        #expect(session.activeProfile.kind == .bFlatClarinet)
    }
}
