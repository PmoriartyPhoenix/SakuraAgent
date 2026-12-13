import Foundation

/// Fetches, decompresses, parses, and indexes each enabled EDRDG dataset —
/// mirrors `KyoikuKanjiFetcher`'s "never block startup, never throw, cache
/// once" shape, extended to three datasets instead of one. `StartupCoordinator`
/// calls `updateIfNeeded()` alongside its existing
/// `kyoikuKanjiFetcher.fetchAndCacheIfNeeded()` call — the same startup
/// concept, not a new one.
nonisolated struct DictionaryUpdateCoordinator {
    private let pageFetcher: any DictionaryPageFetching
    private let extractor: GunzipExtractor
    private let fetchCache: DictionaryFetchCache
    private let index: DictionaryIndex
    private let cacheDirectory: URL

    init(
        pageFetcher: any DictionaryPageFetching = URLSessionDictionaryPageFetcher(),
        extractor: GunzipExtractor = GunzipExtractor(),
        fetchCache: DictionaryFetchCache = DictionaryFetchCache(),
        index: DictionaryIndex = DictionaryLookupStore.shared,
        cacheDirectory: URL = DictionaryUpdateCoordinator.defaultCacheDirectory
    ) {
        self.pageFetcher = pageFetcher
        self.extractor = extractor
        self.fetchCache = fetchCache
        self.index = index
        self.cacheDirectory = cacheDirectory
    }

    static var defaultCacheDirectory: URL {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("SakuraAgent/Dictionaries", isDirectory: true)
    }

    /// Loads every enabled dataset from its on-disk cache first (so
    /// previously-fetched data is available even offline), then
    /// fetches/parses/re-indexes anything never fetched, or enabled and
    /// due for its periodic re-check (`DictionaryFetchCache.isDue`).
    /// Never throws — a failed fetch for one dataset just leaves that
    /// dataset's existing (possibly empty) data in place.
    func updateIfNeeded() async {
        loadEnabledFromDiskCache()
        await updateDueDatasets()
    }

    /// Startup step 1: puts every enabled dataset's cached copy into the
    /// index, so lookups work immediately and offline.
    func loadEnabledFromDiskCache() {
        for dataset in DictionaryCatalog.all where fetchCache.isEnabled(dataset.id) {
            loadFromDiskCacheIfPresent(dataset.id)
        }
    }

    /// Startup step 2: downloads and re-indexes each enabled dataset that was
    /// never fetched or is due for its periodic re-check. Never throws.
    func updateDueDatasets() async {
        for dataset in DictionaryCatalog.all {
            guard fetchCache.isEnabled(dataset.id), fetchCache.isDue(for: dataset.id) else { continue }
            await fetchParseAndIndex(dataset)
        }
    }

    /// Fetches, parses, and indexes one dataset right away — used when the
    /// user enables a previously-off dataset in Settings, or taps "Check Now".
    @discardableResult
    func refresh(_ source: DictionarySource) async -> DictionaryRefreshOutcome {
        await fetchParseAndIndex(DictionaryCatalog.dataset(for: source))
    }

    @discardableResult
    private func fetchParseAndIndex(_ dataset: DictionaryDataset) async -> DictionaryRefreshOutcome {
        guard let gzData = try? await pageFetcher.fetchData(url: dataset.gzURL) else { return .downloadFailed }
        guard let xmlData = try? await extractor.decompress(gzData) else { return .decompressionFailed }
        let entries = Self.parse(xmlData, source: dataset.id)
        guard !entries.isEmpty else { return .noEntriesFound }
        index.replaceEntries(entries, for: dataset.id)
        persistToDiskCache(entries, for: dataset.id)
        fetchCache.setLastFetchedDate(Date(), for: dataset.id)
        return .updated(entryCount: entries.count)
    }

    private static func parse(_ xmlData: Data, source: DictionarySource) -> [DictionaryEntry] {
        let parser = XMLParser(data: xmlData)
        // Internal DTD entity declarations (`&adj-i;` etc.) are declared
        // inline in each file's own `<!DOCTYPE …>` and resolved locally by
        // `XMLParser` regardless of this flag; this only blocks it from
        // ever reaching out over the network for an *external* entity.
        parser.shouldResolveExternalEntities = false
        switch source {
        case .jmdict:
            let delegate = JMdictParserDelegate()
            parser.delegate = delegate
            parser.parse()
            return delegate.entries
        case .jmnedict:
            let delegate = JMnedictParserDelegate()
            parser.delegate = delegate
            parser.parse()
            return delegate.entries
        case .kanjidic:
            let delegate = Kanjidic2ParserDelegate()
            parser.delegate = delegate
            parser.parse()
            return delegate.entries
        }
    }

    private func cacheFileURL(for source: DictionarySource) -> URL {
        cacheDirectory.appendingPathComponent("\(source.rawValue).json")
    }

    private func persistToDiskCache(_ entries: [DictionaryEntry], for source: DictionarySource) {
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: cacheFileURL(for: source))
    }

    private func loadFromDiskCacheIfPresent(_ source: DictionarySource) {
        guard
            let data = try? Data(contentsOf: cacheFileURL(for: source)),
            let entries = try? JSONDecoder().decode([DictionaryEntry].self, from: data)
        else { return }
        index.replaceEntries(entries, for: source)
    }
}
