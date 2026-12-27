import Foundation
import AVFoundation

/// The short tick that counts her in. The first click of the bar is higher.
nonisolated enum CountInClickSound {
    static func samples(sampleRate: Double, isAccent: Bool) -> [Float] {
        let count = Int(sampleRate * 0.04)
        let frequency = isAccent ? 1500.0 : 1000.0
        return (0..<count).map { index in
            let time = Double(index) / sampleRate
            let decay = exp(-time * 90)
            return Float(sin(2 * .pi * frequency * time) * decay * 0.5)
        }
    }
}

/// Plays the count-in click through the speakers; kept thin because it needs real audio hardware.
nonisolated final class CountInClickPlayer: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var isPrepared = false

    init() {}

    func click(isAccent: Bool) {
        prepareIfNeeded()
        let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        let samples = CountInClickSound.samples(sampleRate: rate > 0 ? rate : 44100, isAccent: isAccent)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate > 0 ? rate : 44100, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        for (index, sample) in samples.enumerated() { channel[index] = sample }
        player.scheduleBuffer(buffer, completionHandler: nil)
        if !player.isPlaying { player.play() }
    }

    private func prepareIfNeeded() {
        guard !isPrepared else { return }
        isPrepared = true
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: nil)
        engine.prepare()
        try? engine.start()
    }

    deinit { engine.stop() }
}
