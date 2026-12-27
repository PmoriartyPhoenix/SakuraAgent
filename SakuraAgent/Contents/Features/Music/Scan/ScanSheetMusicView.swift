import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Scan sheet music: pick a picture or PDF, read it, and check the result beside the picture before using it.
/// Reading music from a picture is never perfect, so the review step is always shown.
struct ScanSheetMusicView: View {
    @State private var model = ScanSheetMusicModel()
    @State private var hasAcceptedLicense = false
    /// A picture or PDF to read at once, for example one just downloaded.
    var fileToScan: URL?
    /// Called with the checked score when the person chooses to correct and use it.
    var onUseScore: (MusicScore) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(appString("Scan sheet music")).font(.title3.bold())
            Text(appString("Reading notes from a picture is not perfect. You will check the result against the page before using it."))
                .font(.caption).foregroundStyle(.secondary)
            content
        }
        .padding()
        .task(id: fileToScan) {
            guard let fileToScan, model.stage == .idle else { return }
            hasAcceptedLicense = false
            await model.scan(fileToScan)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.stage {
        case .idle:
            Button(appString("Choose a picture or PDF…"), action: chooseFile)
        case .readerNeeded:
            licenseWarning
        case .installing(let progress):
            ProgressView(appString("Downloading the music reader…"), value: progress)
        case .recognizing:
            ProgressView(appString("Reading the page…"))
        case .review:
            review
        case .failed(let message):
            Text(message).foregroundStyle(.orange)
            Button(appString("Try again")) { model.reset() }
        }
    }

    private var licenseWarning: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(appString("Scanning needs a separate program, the music reader (Audiveris).")).font(.headline)
            ForEach(model.pendingLicense, id: \.name) { component in
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(component.name) \(component.version) — \(component.license)").bold()
                    Text(appString("About \(component.approximateDownloadMegabytes) MB. It runs as a separate program and can be removed in Settings."))
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Link(appString("View license"), destination: component.licenseURL)
                        Link(appString("Source code"), destination: component.sourceURL)
                    }.font(.caption)
                }
            }
            if !model.pendingLicense.isEmpty {
                Toggle(appString("I have read and accept these licenses"), isOn: $hasAcceptedLicense)
            }
            HStack {
                Button(appString("Download")) { Task { await model.acceptLicenseAndInstall() } }
                    .disabled(!model.pendingLicense.isEmpty && !hasAcceptedLicense)
                Button(appString("Cancel")) { model.declineInstall() }
            }
        }
    }

    private var review: some View {
        VStack(alignment: .leading, spacing: 8) {
            let count = model.measuresNeedingALook.count
            Text(count == 0 ? appString("No problems found. Still check it against the page.") : appString("\(count) measures need a look"))
                .font(.headline)
            if let note = model.measuresNeedingALook.first.map({ appString("First one: measure \($0 + 1)") }), count > 0 {
                Text(note).font(.caption)
            }
            HStack(alignment: .top, spacing: 12) {
                if let image = model.sourceImage.flatMap({ NSImage(contentsOf: $0) }) {
                    Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: 320)
                }
                if let score = model.score {
                    ScoreSheetView(score: score)
                }
            }
            HStack {
                Button(appString("Correct and use")) { if let score = model.score { onUseScore(score) } }
                Button(appString("Scan another")) { model.reset() }
            }
        }
    }

    /// `NSOpenPanel`, not `.fileImporter`, like the app's other pickers.
    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .pdf]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        hasAcceptedLicense = false
        Task { await model.scan(url) }
    }
}
