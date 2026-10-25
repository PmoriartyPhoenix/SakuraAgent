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

    private let fetchCache = DictionaryFetchCache()
    private let coordinator = DictionaryUpdateCoordinator()
    private let kyoikuFetcher = KyoikuKanjiFetcher()
    private let kyoikuCache = KyoikuKanjiCache()

    init() {
        let cache = DictionaryFetchCache()
        _isJMnedictEnabled = State(initialValue: cache.isEnabled(.jmnedict))
        _isKanjidicEnabled = State(initialValue: cache.isEnabled(.kanjidic))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(String(localized: "Default (can't be removed, but can be refreshed)"))
                .font(.subheadline)
                .foregroundStyle(.secondary)

            defaultRow(
                title: DictionaryCatalog.jmdict.displayName,
                lastUpdated: fetchCache.lastFetchedDate(for: .jmdict),
                isRefreshing: refreshingSource == .jmdict
            ) {
                Task { await refresh(.jmdict) }
            }

            defaultRow(
                title: String(localized: "Kyōiku Kanji Grade List"),
                lastUpdated: nil,
                isRefreshing: isRefreshingKyoiku
            ) {
                Task {
                    isRefreshingKyoiku = true
                    kyoikuCache.clear()
                    _ = await kyoikuFetcher.fetchAndCacheIfNeeded()
                    isRefreshingKyoiku = false
                }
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

    private func defaultRow(title: String, lastUpdated: Date?, isRefreshing: Bool, action: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(lastUpdated.map { String(localized: "Updated \($0.formatted(.relative(presentation: .named)))") } ?? String(localized: "Not yet downloaded"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if isRefreshing {
                ProgressView().controlSize(.small)
            } else {
                Button(String(localized: "Check Now"), action: action)
            }
        }
    }

    private func toggleRow(title: String, isOn: Binding<Bool>, source: DictionarySource) -> some View {
        HStack {
            Toggle(title, isOn: isOn)
            Spacer()
            if refreshingSource == source {
                ProgressView().controlSize(.small)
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
        await coordinator.refresh(source)
        refreshingSource = nil
    }
}
