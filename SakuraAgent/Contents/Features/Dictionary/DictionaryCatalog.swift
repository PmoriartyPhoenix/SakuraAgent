import Foundation

/// One fetchable EDRDG dataset. `isDefault` datasets (JMdict only) are
/// fetched automatically and can't be removed from Settings, just
/// refreshed — confirmed: "static" means not-removable, not "never
/// updates." The kyōiku-kanji grade list is deliberately *not* a case
/// here even though it's shown in the same Settings list: it's a different
/// system end to end (HTML/JSON, not EDRDG XML — see `KyoikuKanjiFetcher`),
/// just displayed alongside these for one consistent "reference data"
/// catalog view.
nonisolated struct DictionaryDataset: Identifiable, Equatable, Sendable {
    var id: DictionarySource
    var displayName: String
    var gzURL: URL
    var isDefault: Bool
}

/// Why a dictionary refresh did or didn't produce data — shown in Settings
/// so a failed Download/Check never looks like nothing happened.
nonisolated enum DictionaryRefreshOutcome: Equatable, Sendable {
    case updated(entryCount: Int)
    case downloadFailed
    case decompressionFailed
    case noEntriesFound

    var isSuccess: Bool {
        if case .updated = self { return true }
        return false
    }

    var message: String {
        switch self {
        case .updated(let count): return String(localized: "Downloaded \(count) entries")
        case .downloadFailed: return String(localized: "Couldn't download — check your internet connection and try again")
        case .decompressionFailed: return String(localized: "Downloaded, but the file couldn't be unpacked")
        case .noEntriesFound: return String(localized: "Downloaded, but no entries could be read from it")
        }
    }
}

nonisolated enum DictionaryCatalog {
    static let jmdict = DictionaryDataset(
        id: .jmdict,
        displayName: String(localized: "Japanese–English Dictionary (JMdict)"),
        gzURL: URL(string: "https://www.edrdg.org/pub/Nihongo/JMdict_e.gz")!,
        isDefault: true
    )

    static let jmnedict = DictionaryDataset(
        id: .jmnedict,
        displayName: String(localized: "Place & Personal Names (JMnedict)"),
        gzURL: URL(string: "https://www.edrdg.org/pub/Nihongo/JMnedict.xml.gz")!,
        isDefault: false
    )

    static let kanjidic = DictionaryDataset(
        id: .kanjidic,
        displayName: String(localized: "Kanji Readings & Meanings (KANJIDIC2)"),
        gzURL: URL(string: "https://www.edrdg.org/kanjidic/kanjidic2.xml.gz")!,
        isDefault: false
    )

    static let all: [DictionaryDataset] = [jmdict, jmnedict, kanjidic]

    static func dataset(for source: DictionarySource) -> DictionaryDataset {
        switch source {
        case .jmdict: return jmdict
        case .jmnedict: return jmnedict
        case .kanjidic: return kanjidic
        }
    }
}
