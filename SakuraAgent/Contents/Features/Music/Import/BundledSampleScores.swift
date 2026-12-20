import Foundation

/// A score that ships inside the app so there is something to open before
/// any search or download. Sources and licenses are in
/// `Resources/Music/Samples/SOURCES.md` and `THIRD_PARTY_LICENSES.md`.
nonisolated struct BundledSampleScore: Equatable, Sendable {
    let title: String
    let composer: String
    /// File name without extension inside the app's resources.
    let resourceName: String
    let fileExtension: String
    /// Length of an incomplete first measure (a MIDI file cannot say so itself); 0 = none.
    var pickupQuarterNotes = 0.0
}

nonisolated enum BundledSampleScores {
    static let all: [BundledSampleScore] = [
        BundledSampleScore(
            title: "Für Elise", composer: "Ludwig van Beethoven",
            resourceName: "Fur-Elise-WoO59", fileExtension: "mid",
            pickupQuarterNotes: 0.5 // the opening E–D♯ is one eighth note before the first barline
        ),
        BundledSampleScore(
            title: "Ode to Joy (piano)", composer: "Ludwig van Beethoven",
            resourceName: "Ode-to-Joy-Piano", fileExtension: "musicxml"
        ),
        BundledSampleScore(
            title: "Ode to Joy (B♭ clarinet)", composer: "Ludwig van Beethoven",
            resourceName: "Ode-to-Joy-Clarinet", fileExtension: "musicxml"
        ),
    ]

    /// Where a sample's file is in `bundle`, or `nil` if it is missing.
    static func url(for sample: BundledSampleScore, in bundle: Bundle = .main) -> URL? {
        bundle.url(forResource: sample.resourceName, withExtension: sample.fileExtension)
    }

    /// Imports a bundled sample; the sample's own title and composer replace
    /// whatever the file format could provide (MIDI carries neither reliably).
    static func load(_ sample: BundledSampleScore, from bundle: Bundle = .main, importer: ScoreImporter = ScoreImporter()) async throws -> MusicScore {
        guard let fileURL = url(for: sample, in: bundle) else { throw ScoreImportError.unreadableFile }
        var score = try await importer.importScore(from: fileURL, midiPickupQuarterNotes: sample.pickupQuarterNotes)
        score.title = sample.title
        score.composer = sample.composer
        return score
    }
}
