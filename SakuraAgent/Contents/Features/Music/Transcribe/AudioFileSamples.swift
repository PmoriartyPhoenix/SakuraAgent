import Foundation
import AVFoundation

nonisolated enum AudioFileReadError: Error, Equatable {
    case couldNotOpen
    case empty
    /// Longer than `AudioFileSamples.maximumSeconds`.
    case tooLong
}

/// A whole audio file as one mono stream of samples, for transcribing a recording.
nonisolated struct AudioFileSamples: Sendable {
    /// Fifteen minutes keeps the samples (about 200 MB at 44.1 kHz) from filling memory.
    static let maximumSeconds = 15.0 * 60

    let samples: [Float]
    let sampleRate: Double

    /// Reads any format macOS can decode (WAV, AIFF, M4A, MP3, FLAC...), mixing the channels to mono.
    static func read(from url: URL) throws -> AudioFileSamples {
        guard let file = try? AVAudioFile(forReading: url) else { throw AudioFileReadError.couldNotOpen }
        let format = file.processingFormat
        let sampleRate = format.sampleRate
        guard file.length > 0, sampleRate > 0 else { throw AudioFileReadError.empty }
        guard Double(file.length) / sampleRate <= maximumSeconds else { throw AudioFileReadError.tooLong }

        var mono: [Float] = []
        mono.reserveCapacity(Int(file.length))
        let chunkFrames: AVAudioFrameCount = 65_536
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunkFrames) else { throw AudioFileReadError.couldNotOpen }
        let channelCount = Int(format.channelCount)
        while file.framePosition < file.length {
            do { try file.read(into: buffer, frameCount: chunkFrames) } catch { throw AudioFileReadError.couldNotOpen }
            let frames = Int(buffer.frameLength)
            guard frames > 0, let channels = buffer.floatChannelData else { break }
            for index in 0..<frames {
                var sum: Float = 0
                for channel in 0..<channelCount { sum += channels[channel][index] }
                mono.append(sum / Float(channelCount))
            }
        }
        guard !mono.isEmpty else { throw AudioFileReadError.empty }
        return AudioFileSamples(samples: mono, sampleRate: sampleRate)
    }
}
