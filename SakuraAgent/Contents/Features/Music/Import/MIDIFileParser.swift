import Foundation

nonisolated enum MIDIImportError: Error, Equatable {
    /// Not a Standard MIDI File (missing `MThd`/`MTrk`, or truncated data).
    case malformedFile
    /// SMPTE time division is not supported; only ticks per quarter note.
    case unsupportedTimeDivision
    /// The file holds no pitched notes.
    case noNotes
}

/// One played note read from a MIDI file, in file ticks.
nonisolated struct MIDINoteSpan: Equatable, Sendable {
    let startTick: Int
    let endTick: Int
    let midiNumber: Int
}

/// What the score builder needs from a Standard MIDI File.
nonisolated struct MIDIFileContent: Equatable, Sendable {
    var ticksPerQuarterNote: Int
    var notes: [MIDINoteSpan]
    var tempoBeatsPerMinute: Double?
    var beatsPerMeasure: Int?
    var beatUnit: Int?
    var keyFifths: Int?
    var title: String?
}

/// Reads a Standard MIDI File (format 0 or 1): notes, first tempo, time and
/// key signature, and the first track name. Percussion (channel 10) is skipped.
nonisolated enum MIDIFileParser {
    static func parse(data: Data) throws -> MIDIFileContent {
        var reader = ByteReader(bytes: [UInt8](data))

        // Header chunk: "MThd", length 6, format, track count, time division.
        guard try reader.readTag() == "MThd" else { throw MIDIImportError.malformedFile }
        let headerLength = try reader.readUInt32()
        guard headerLength >= 6 else { throw MIDIImportError.malformedFile }
        _ = try reader.readUInt16() // format
        let trackCount = try reader.readUInt16()
        let division = try reader.readUInt16()
        try reader.skip(headerLength - 6)
        guard division & 0x8000 == 0, division > 0 else { throw MIDIImportError.unsupportedTimeDivision }

        var content = MIDIFileContent(ticksPerQuarterNote: division, notes: [])
        for _ in 0..<trackCount {
            guard reader.hasBytes else { break }
            guard try reader.readTag() == "MTrk" else { throw MIDIImportError.malformedFile }
            let trackLength = try reader.readUInt32()
            var trackReader = try reader.subReader(length: trackLength)
            try readTrack(&trackReader, into: &content)
        }
        return content
    }

    // MARK: Track events

    private static func readTrack(_ reader: inout ByteReader, into content: inout MIDIFileContent) throws {
        var currentTick = 0
        var runningStatus: UInt8 = 0
        // Notes that have started and not yet ended, keyed by channel and note number.
        var openNotes: [Int: [Int]] = [:]

        while reader.hasBytes {
            currentTick += try reader.readVariableLength()
            var status = try reader.readByte()
            if status < 0x80 {
                // Running status: this byte is already the first data byte.
                guard runningStatus != 0 else { throw MIDIImportError.malformedFile }
                reader.stepBack()
                status = runningStatus
            } else if status < 0xF0 {
                runningStatus = status
            }

            switch status {
            case 0xFF:
                let metaType = try reader.readByte()
                let length = try reader.readVariableLength()
                let payload = try reader.readBytes(length)
                applyMeta(type: metaType, payload: payload, to: &content)
            case 0xF0, 0xF7:
                try reader.skip(try reader.readVariableLength())
            default:
                let channel = Int(status & 0x0F)
                switch status & 0xF0 {
                case 0x80, 0x90:
                    let note = Int(try reader.readByte())
                    let velocity = Int(try reader.readByte())
                    let isNoteOn = status & 0xF0 == 0x90 && velocity > 0
                    let key = channel * 128 + note
                    if isNoteOn {
                        openNotes[key, default: []].append(currentTick)
                    } else if var starts = openNotes[key], !starts.isEmpty {
                        let startTick = starts.removeFirst()
                        openNotes[key] = starts
                        if channel != 9 {
                            content.notes.append(MIDINoteSpan(startTick: startTick, endTick: currentTick, midiNumber: note))
                        }
                    }
                case 0xC0, 0xD0:
                    _ = try reader.readByte()
                default:
                    // Polyphonic pressure, controller, pitch bend: two data bytes.
                    _ = try reader.readByte()
                    _ = try reader.readByte()
                }
            }
        }

        // Notes still sounding at the end of the track end with the track.
        for (key, starts) in openNotes where key / 128 != 9 {
            for startTick in starts {
                content.notes.append(MIDINoteSpan(startTick: startTick, endTick: max(currentTick, startTick + 1), midiNumber: key % 128))
            }
        }
    }

    private static func applyMeta(type: UInt8, payload: [UInt8], to content: inout MIDIFileContent) {
        switch type {
        case 0x03 where content.title == nil:
            // Track name; the first one is usually the piece's title.
            let name = String(decoding: payload, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty { content.title = name }
        case 0x51 where payload.count == 3 && content.tempoBeatsPerMinute == nil:
            // Microseconds per quarter note.
            let microseconds = (Int(payload[0]) << 16) | (Int(payload[1]) << 8) | Int(payload[2])
            if microseconds > 0 { content.tempoBeatsPerMinute = 60_000_000.0 / Double(microseconds) }
        case 0x58 where payload.count >= 2 && content.beatsPerMeasure == nil:
            content.beatsPerMeasure = Int(payload[0])
            content.beatUnit = 1 << Int(min(payload[1], 6))
        case 0x59 where payload.count >= 1 && content.keyFifths == nil:
            content.keyFifths = Int(Int8(bitPattern: payload[0]))
        default:
            break
        }
    }
}

/// Bounds-checked big-endian reader over a byte array.
private nonisolated struct ByteReader {
    let bytes: [UInt8]
    var position = 0

    init(bytes: [UInt8]) { self.bytes = bytes }

    var hasBytes: Bool { position < bytes.count }

    mutating func stepBack() { position -= 1 }

    mutating func readByte() throws -> UInt8 {
        guard position < bytes.count else { throw MIDIImportError.malformedFile }
        defer { position += 1 }
        return bytes[position]
    }

    mutating func readBytes(_ count: Int) throws -> [UInt8] {
        guard count >= 0, position + count <= bytes.count else { throw MIDIImportError.malformedFile }
        defer { position += count }
        return Array(bytes[position..<position + count])
    }

    mutating func skip(_ count: Int) throws { _ = try readBytes(count) }

    mutating func readTag() throws -> String {
        String(decoding: try readBytes(4), as: UTF8.self)
    }

    mutating func readUInt16() throws -> Int {
        let pair = try readBytes(2)
        return (Int(pair[0]) << 8) | Int(pair[1])
    }

    mutating func readUInt32() throws -> Int {
        let quad = try readBytes(4)
        return quad.reduce(0) { ($0 << 8) | Int($1) }
    }

    /// MIDI variable-length quantity: 7 bits per byte, high bit means "more".
    mutating func readVariableLength() throws -> Int {
        var value = 0
        for _ in 0..<4 {
            let byte = try readByte()
            value = (value << 7) | Int(byte & 0x7F)
            if byte & 0x80 == 0 { return value }
        }
        throw MIDIImportError.malformedFile
    }

    /// A reader limited to the next `length` bytes (one track chunk).
    mutating func subReader(length: Int) throws -> ByteReader {
        ByteReader(bytes: try readBytes(length))
    }
}
