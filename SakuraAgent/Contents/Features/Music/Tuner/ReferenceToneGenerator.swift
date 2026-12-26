import Foundation
import AVFoundation
import os

/// Makes a steady sine tone, with a short fade in and out so starting and stopping do not click.
/// Pure maths on its own state, so it can be tested without sound hardware.
nonisolated struct ReferenceToneGenerator: Sendable {
    let sampleRate: Double
    var frequencyHz: Double
    var amplitude: Float = 0.25
    /// Seconds to fade in or out.
    var fadeSeconds = 0.02

    private var phase = 0.0
    private var gain: Float = 0
    /// Whether the tone should be sounding; the gain moves toward 1 or 0 over `fadeSeconds`.
    var isOn = false

    init(sampleRate: Double, frequencyHz: Double) {
        self.sampleRate = sampleRate
        self.frequencyHz = frequencyHz
    }

    /// Fills `buffer` with the next samples.
    mutating func render(into buffer: UnsafeMutableBufferPointer<Float>) {
        let phaseStep = 2 * Double.pi * frequencyHz / sampleRate
        let gainStep = Float(1 / max(fadeSeconds * sampleRate, 1))
        for index in buffer.indices {
            if isOn { gain = min(1, gain + gainStep) } else { gain = max(0, gain - gainStep) }
            buffer[index] = amplitude * gain * Float(sin(phase))
            phase += phaseStep
            if phase > 2 * Double.pi { phase -= 2 * Double.pi }
        }
    }

    /// Convenience for tests: the next `count` samples as an array.
    mutating func samples(count: Int) -> [Float] {
        var output = [Float](repeating: 0, count: count)
        output.withUnsafeMutableBufferPointer { render(into: $0) }
        return output
    }
}

/// Plays the reference tone through the speakers. Kept apart from the generator because it needs
/// real audio hardware.
nonisolated final class ReferenceTonePlayer: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let generator: OSAllocatedUnfairLock<ReferenceToneGenerator>
    private var sourceNode: AVAudioSourceNode?

    init() {
        let rate = AVAudioEngine().outputNode.outputFormat(forBus: 0).sampleRate
        generator = OSAllocatedUnfairLock(initialState: ReferenceToneGenerator(sampleRate: rate > 0 ? rate : 44100, frequencyHz: 440))
    }

    /// Starts (or retunes) the tone at `frequencyHz`.
    func play(frequencyHz: Double) {
        generator.withLock { $0.frequencyHz = frequencyHz; $0.isOn = true }
        startEngineIfNeeded()
    }

    /// Fades the tone out.
    func stop() {
        generator.withLock { $0.isOn = false }
    }

    private func startEngineIfNeeded() {
        guard sourceNode == nil else { return }
        let rate = generator.withLock { $0.sampleRate }
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else { return }
        let node = AVAudioSourceNode(format: format) { [generator] _, _, frameCount, audioBufferList in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            for audioBuffer in buffers {
                guard let data = audioBuffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                let output = UnsafeMutableBufferPointer(start: data, count: Int(frameCount))
                generator.withLock { $0.render(into: output) }
            }
            return noErr
        }
        sourceNode = node
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        engine.prepare()
        try? engine.start()
    }

    deinit {
        engine.stop()
    }
}
