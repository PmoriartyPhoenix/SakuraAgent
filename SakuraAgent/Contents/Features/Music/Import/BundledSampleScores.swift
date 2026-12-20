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
}

nonisolated enum BundledSampleScores {
    static let all: [BundledSampleScore] = [
        BundledSampleScore(
            title: "Für Elise", composer: "Ludwig van Beethoven",
            resourceName: "Fur-Elise-WoO59", fileExtension: "mid"
        )
    ]

    /// Where a sample's file is in `bundle`, or `nil` if it is missing.
    static func url(for sample: BundledSampleScore, in bundle: Bundle = .main) -> URL? {
        bundle.url(forResource: sample.resourceName, withExtension: sample.fileExtension)
    }

    /// Imports a bundled sample; the sample's own title and composer replace
    /// whatever the file format could provide (MIDI carries neither reliably).
    static func load(_ sample: BundledSampleScore, from bundle: Bundle = .main, importer: ScoreImporter = ScoreImporter()) async throws -> MusicScore {
        guard let fileURL = url(for: sample, in: bundle) else { throw ScoreImportError.unreadableFile }
        var score = try await importer.importScore(from: fileURL)
        score.title = sample.title
        score.composer = sample.composer
        return score
    }
}
