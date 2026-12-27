import Foundation

/// Writes a score as a Standard MIDI File (format 0), the inverse of `MIDIFileParser`. The notes are the ones that sound
/// (a B♭ clarinet's written C is written as B♭), with loudness, tempo, time and key signature. Fermata pauses are not stretched.
nonisolated enum MIDIFileWriter {
    static let ticksPerQuarter = 480

    static func data(for score: MusicScore, program: UInt8 = 0) -> Data {
        var timeline = ScorePlaybackBuilder.build(score: score)
        if timeline.tempoChanges.isEmpty { timeline.tempoChanges = [TempoChange(quarter: 0, beatsPerMinute: score.initialTempoBeatsPerMinute ?? ScorePlaybackBuilder.defaultTempo)] }

        // (tick, order, bytes): at the same tick, note-offs go before note-ons so a repeated note is heard twice.
        var events: [(tick: Int, order: Int, bytes: [UInt8])] = []
        let first = score.parts.first?.measures.first
        events.append((0, 0, meta(0x03, Array(score.title.utf8.prefix(100)))))
        if let first {
            let unit = UInt8(max(first.beatUnit, 1).trailingZeroBitCount)
            events.append((0, 1, meta(0x58, [UInt8(clamping: first.beatsPerMeasure), unit, 24, 8])))
            events.append((0, 1, meta(0x59, [UInt8(bitPattern: Int8(clamping: first.keyFifths)), first.keyIsMinor ? 1 : 0])))
        }
        events.append((0, 2, [0xC0, program]))
        for change in timeline.tempoChanges {
            let microseconds = Int((60_000_000 / max(change.beatsPerMinute, 1)).rounded())
            events.append((tick(change.quarter), 1, meta(0x51, [UInt8((microseconds >> 16) & 0xFF), UInt8((microseconds >> 8) & 0xFF), UInt8(microseconds & 0xFF)])))
        }
        for note in timeline.events {
            let start = tick(note.startQuarter)
            let end = max(tick(note.endQuarter), start + 1)
            let key = UInt8(clamping: note.midiNumber)
            events.append((start, 4, [0x90, key, UInt8(clamping: note.velocity)]))
            events.append((end, 3, [0x80, key, 0]))
        }
        events.sort { ($0.tick, $0.order) < ($1.tick, $1.order) }

        var track: [UInt8] = []
        var lastTick = 0
        for event in events {
            track += variableLength(event.tick - lastTick)
            track += event.bytes
            lastTick = event.tick
        }
        track += [0x00, 0xFF, 0x2F, 0x00]

        var file = Data("MThd".utf8)
        file.append(contentsOf: [0, 0, 0, 6, 0, 0, 0, 1, UInt8(ticksPerQuarter >> 8), UInt8(ticksPerQuarter & 0xFF)])
        file.append(contentsOf: Data("MTrk".utf8))
        file.append(contentsOf: [UInt8((track.count >> 24) & 0xFF), UInt8((track.count >> 16) & 0xFF), UInt8((track.count >> 8) & 0xFF), UInt8(track.count & 0xFF)])
        file.append(contentsOf: track)
        return file
    }

    private static func tick(_ quarter: Double) -> Int { Int((quarter * Double(ticksPerQuarter)).rounded()) }

    private static func meta(_ type: UInt8, _ payload: [UInt8]) -> [UInt8] {
        [0xFF, type] + variableLength(payload.count) + payload
    }

    /// A number in MIDI's variable-length form: seven bits a byte, the last byte without the top bit set.
    static func variableLength(_ value: Int) -> [UInt8] {
        var remaining = max(value, 0)
        var bytes = [UInt8(remaining & 0x7F)]
        remaining >>= 7
        while remaining > 0 {
            bytes.insert(UInt8(remaining & 0x7F) | 0x80, at: 0)
            remaining >>= 7
        }
        return bytes
    }
}
