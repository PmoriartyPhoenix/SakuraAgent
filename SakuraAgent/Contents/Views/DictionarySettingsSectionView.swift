import SwiftUI

/// Settings → Dictionaries. JMdict and the kyōiku-kanji grade list are
/// both "default": fetched automatically, refreshable, never removable
/// (confirmed: "static" means not-removable, not "never updates").
/// JMnedict and KANJIDIC2 are opt-in — toggling one on fetches and indexes
/// it right away; toggling off drops its data.
struct DictionarySettingsSectionView: View {
    @State private var isJMnedictEnabled: Bool
    @State private var isKanjidicEnabled: Bool
    @State private var isRefreshingKyoiku = false
    @State private var refreshingSource: DictionarySource?
    /// The last Download / Check Now result per row, so a failure is visible
    /// instead of the button seeming to do nothing.
    @State private var lastOutcomeMessage: [String: (text: String, isSuccess: Bool)] = [:]
    @State private var isKyoikuDownloaded: Bool

    private let fetchCache = DictionaryFetchCache()
    private let coordinator = DictionaryUpdateCoordinator()
    private let kyoikuFetcher = KyoikuKanjiFetcher()
    private let kyoikuCache = KyoikuKanjiCache()

    init() {
        let cache = DictionaryFetchCache()
        _isJMnedictEnabled = State(initialValue: cache.isEnabled(.jmnedict))
        _isKanjidicEnabled = State(initialValue: cache.isEnabled(.kanjidic))
        _isKyoikuDownloaded = State(initialValue: KyoikuKanjiCache().kanjiByGrade != nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(String(localized: "Default (can't be removed, but can be refreshed)"))
                .font(.subheadline)
                .foregroundStyle(.secondary)

            defaultRow(
                title: DictionaryCatalog.jmdict.displayName,
                rowID: DictionarySource.jmdict.rawValue,
                lastUpdated: fetchCache.lastFetchedDate(for: .jmdict),
                isDownloaded: fetchCache.lastFetchedDate(for: .jmdict) != nil,
                isRefreshing: refreshingSource == .jmdict
            ) {
                Task { await refresh(.jmdict) }
            }

            defaultRow(
                title: String(localized: "Kyōiku Kanji Grade List"),
                rowID: "kyoiku",
                lastUpdated: nil,
                isDownloaded: isKyoikuDownloaded,
                isRefreshing: isRefreshingKyoiku
            ) {
                Task { await refreshKyoiku() }
            }

            Divider()

            Text(String(localized: "Available"))
                .font(.subheadline)
                .foregroundStyle(.secondary)

            toggleRow(title: DictionaryCatalog.jmnedict.displayName, isOn: $isJMnedictEnabled, source: .jmnedict)
            toggleRow(title: DictionaryCatalog.kanjidic.displayName, isOn: $isKanjidicEnabled, source: .kanjidic)
        }
        .padding(.horizontal, 24)
        .onChange(of: isJMnedictEnabled) { _, newValue in setEnabled(newValue, source: .jmnedict) }
        .onChange(of: isKanjidicEnabled) { _, newValue in setEnabled(newValue, source: .kanjidic) }
    }

    private func defaultRow(title: String, rowID: String, lastUpdated: Date?, isDownloaded: Bool, isRefreshing: Bool, action: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(statusText(lastUpdated: lastUpdated, isDownloaded: isDownloaded))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let outcome = lastOutcomeMessage[rowID] {
                    Text(outcome.text)
                        .font(.caption)
                        .foregroundStyle(outcome.isSuccess ? Color.green : Color.red)
                }
            }
            Spacer()
            if isRefreshing {
                ProgressView().controlSize(.small)
            } else {
                // "Download" until it has been fetched once, then "Check Now".
                Button(isDownloaded ? String(localized: "Check Now") : String(localized: "Download"), action: action)
                .help(isDownloaded ? String(localized: "Check for a newer version of the dictionary") : String(localized: "Download the dictionary so word lookups work offline"))
            }
        }
    }

    private func statusText(lastUpdated: Date?, isDownloaded: Bool) -> String {
        if let lastUpdated {
            return String(localized: "Updated \(lastUpdated.formatted(.relative(presentation: .named)))")
        }
        return isDownloaded ? String(localized: "Downloaded") : String(localized: "Not yet downloaded")
    }

    private func toggleRow(title: String, isOn: Binding<Bool>, source: DictionarySource) -> some View {
        let lastUpdated = fetchCache.lastFetchedDate(for: source)
        return VStack(alignment: .leading, spacing: 2) {
            HStack {
                Toggle(title, isOn: isOn)
                Spacer()
                if refreshingSource == source {
                    ProgressView().controlSize(.small)
                } else if isOn.wrappedValue {
                    // Turning it on starts a download; if that failed, this retries
                    // it without having to switch the toggle off and on again.
                    Button(lastUpdated == nil ? String(localized: "Download") : String(localized: "Check Now")) {
                        Task { await refresh(source) }
                    }
                    .help(lastUpdated == nil ? String(localized: "Download the dictionary so word lookups work offline") : String(localized: "Check for a newer version of the dictionary"))
                }
            }
            if isOn.wrappedValue {
                Text(statusText(lastUpdated: lastUpdated, isDownloaded: lastUpdated != nil))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let outcome = lastOutcomeMessage[source.rawValue] {
                Text(outcome.text)
                    .font(.caption)
                    .foregroundStyle(outcome.isSuccess ? Color.green : Color.red)
            }
        }
    }

    private func setEnabled(_ enabled: Bool, source: DictionarySource) {
        fetchCache.setEnabled(enabled, for: source)
        guard enabled else { return }
        Task { await refresh(source) }
    }

    private func refresh(_ source: DictionarySource) async {
        refreshingSource = source
        let outcome = await coordinator.refresh(source)
        lastOutcomeMessage[source.rawValue] = (outcome.message, outcome.isSuccess)
        refreshingSource = nil
    }

    private func refreshKyoiku() async {
        isRefreshingKyoiku = true
        kyoikuCache.clear()
        let didFetch = await kyoikuFetcher.fetchAndCacheIfNeeded()
        isKyoikuDownloaded = kyoikuCache.kanjiByGrade != nil
        lastOutcomeMessage["kyoiku"] = didFetch
            ? (String(localized: "Downloaded the grade list"), true)
            : (String(localized: "Couldn't download — check your internet connection and try again"), false)
        isRefreshingKyoiku = false
    }
}
