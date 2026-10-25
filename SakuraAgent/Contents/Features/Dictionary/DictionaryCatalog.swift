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

nonisolated enum DictionaryCatalog {
    static let jmdict = DictionaryDataset(
        id: .jmdict,
        displayName: String(localized: "Japanese–English Dictionary (JMdict)"),
        gzURL: URL(string: "http://ftp.edrdg.org/pub/Nihongo/JMdict_e.gz")!,
        isDefault: true
    )

    static let jmnedict = DictionaryDataset(
        id: .jmnedict,
        displayName: String(localized: "Place & Personal Names (JMnedict)"),
        gzURL: URL(string: "http://ftp.edrdg.org/pub/Nihongo/JMnedict.xml.gz")!,
        isDefault: false
    )

    static let kanjidic = DictionaryDataset(
        id: .kanjidic,
        displayName: String(localized: "Kanji Readings & Meanings (KANJIDIC2)"),
        gzURL: URL(string: "http://www.edrdg.org/kanjidic/kanjidic2.xml.gz")!,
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
