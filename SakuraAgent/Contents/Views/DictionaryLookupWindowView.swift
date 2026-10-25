import SwiftUI

/// A standalone word/kanji lookup tool, opened from `MainChatWindowView`'s
/// toolbar as a sibling `Window` scene (`id: "dictionary-lookup"`) — same
/// pattern the Equation Pad and dictation windows already use. Searches
/// whichever datasets `DictionaryFetchCache` currently has enabled;
/// results are tagged by source so it's clear whether a hit came from the
/// general dictionary, names, or kanji readings.
struct DictionaryLookupWindowView: View {
    @State private var query = ""
    @State private var results: [DictionaryEntry] = []
    @State private var hasSearched = false

    private let store = DictionaryLookupStore()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField(String(localized: "Look up a word, name, or kanji"), text: $query)
                .textFieldStyle(.roundedBorder)
                .onSubmit(search)

            Group {
                if !hasSearched {
                    Text(String(localized: "Type a word, an English meaning, or a kanji, then press Return."))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                } else if results.isEmpty {
                    Text(String(localized: "No results."))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                } else {
                    List(results, id: \.self) { entry in
                        resultRow(entry)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding()
        .frame(minWidth: 420, minHeight: 360)
    }

    private func resultRow(_ entry: DictionaryEntry) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(entry.displayForm).font(.headline)
                if !entry.reading.isEmpty, entry.reading != entry.displayForm {
                    Text(entry.reading).foregroundStyle(.secondary)
                }
                Spacer()
                Text(sourceLabel(entry.source))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            if !entry.glosses.isEmpty {
                Text(entry.glosses.joined(separator: "; "))
                    .font(.callout)
            }
        }
        .padding(.vertical, 2)
    }

    private func search() {
        results = store.lookupEitherDirection(query)
        hasSearched = true
    }

    private func sourceLabel(_ source: DictionarySource) -> String {
        switch source {
        case .jmdict: return String(localized: "Dictionary")
        case .jmnedict: return String(localized: "Name")
        case .kanjidic: return String(localized: "Kanji")
        }
    }
}
