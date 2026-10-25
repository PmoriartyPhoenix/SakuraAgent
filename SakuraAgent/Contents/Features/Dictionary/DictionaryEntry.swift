import Foundation

/// Which EDRDG dataset a `DictionaryEntry` came from — also the catalog
/// identifier `DictionaryFetchCache`/`DictionaryUpdateCoordinator` key their
/// per-dataset state by.
nonisolated enum DictionarySource: String, Codable, Equatable, Hashable, Sendable {
    case jmdict
    case jmnedict
    case kanjidic
}

/// One looked-up word, name, or kanji. `kanji` is empty only for a
/// kana-only JMdict entry with no kanji form at all — `DictionaryIndex`
/// falls back to `reading` as the display form in that case.
nonisolated struct DictionaryEntry: Equatable, Hashable, Sendable, Codable {
    var kanji: String
    var reading: String
    var glosses: [String]
    var source: DictionarySource
    /// KANJIDIC2 only — the kyōiku grade this character is taught in,
    /// `nil` for every JMdict/JMnedict entry and for KANJIDIC2 characters
    /// outside the elementary-school set.
    var grade: Int?

    var displayForm: String { kanji.isEmpty ? reading : kanji }
}
