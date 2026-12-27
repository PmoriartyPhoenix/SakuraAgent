import SwiftUI
import AppKit

/// The "Find sheet music" box. A result is either Open (a trusted direct file: asks first) or Link only (opens in the browser).
struct FindSheetMusicView: View {
    @Bindable var model: FindSheetMusicModel
    let instrument: SheetMusicInstrument?
    /// Called with what a confirmed download produced.
    var onOutcome: (FoundSheetMusicOutcome) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(appString("Find sheet music")).font(.title3.bold())
            HStack {
                TextField(appString("Piece or composer, for example Für Elise"), text: $model.query)
                    .onSubmit { search() }
                Picker(appString("Level"), selection: $model.difficulty) {
                    Text(appString("Easy")).tag(SheetMusicDifficulty.beginner)
                    Text(appString("Middle")).tag(SheetMusicDifficulty.intermediate)
                    Text(appString("Advanced")).tag(SheetMusicDifficulty.advanced)
                }
                .frame(width: 150)
                Button(appString("Find"), action: search).disabled(!model.canSearch)
            }
            if model.isSearching { ProgressView(appString("Looking…")) }
            if model.isDownloading { ProgressView(appString("Downloading…")) }
            if let message = model.message { Text(message).font(.callout).foregroundStyle(.orange) }
            if let outcome = model.outcome {
                results(outcome)
            }
        }
        .padding()
        .confirmationDialog(
            appString("Download this file?"),
            isPresented: Binding(get: { model.pending != nil }, set: { if !$0 { model.cancelDownload() } }),
            titleVisibility: .visible,
            presenting: model.pending
        ) { _ in
            Button(appString("Download and open")) {
                Task { if let result = await model.confirmDownload() { onOutcome(result) } }
            }
            Button(appString("Cancel"), role: .cancel) { model.cancelDownload() }
        } message: { item in
            Text(appString("From \(item.host). Size: \(FindSheetMusicModel.sizeText(item.byteCount)). The site says what license it has; SakuraAgent does not check it."))
        }
    }

    private func results(_ outcome: SheetMusicFindOutcome) -> some View {
        List {
            ForEach(outcome.results) { result in
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(result.title).lineLimit(2)
                        Text(result.host).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    switch result.access {
                    case .download:
                        Button(appString("Open")) { Task { await model.open(result) } }
                    case .linkOnly:
                        Button(appString("Link only")) { Task { await model.open(result) } }
                            .help(appString("Opens the page in your browser. SakuraAgent does not download it."))
                    }
                }
            }
            if !outcome.sourcePages.isEmpty {
                Section(appString("Search these sites yourself")) {
                    ForEach(outcome.sourcePages, id: \.self) { page in
                        Button(page.host ?? page.absoluteString) { model.openSourcePage(page) }.buttonStyle(.link)
                    }
                }
            }
        }
        .frame(minHeight: 200)
    }

    private func search() {
        Task { await model.search(instrument: instrument) }
    }
}

extension FindSheetMusicModel {
    /// The app's real browser opening, used by the Music window.
    static func openInBrowser(_ url: URL) { NSWorkspace.shared.open(url) }
}
