import Foundation
import Observation

/// Where a scan is: each step the person sees, in order.
enum ScanStage: Equatable {
    case idle
    /// The reader is not installed; the person decides whether to download it.
    case readerNeeded
    case installing(progress: Double)
    case recognizing
    /// A score was read; the person checks it against the picture.
    case review
    case failed(String)
}

/// Runs scanning from the picture to a checked score: install the reader (after its license is accepted), read the page,
/// validate the result and hand it over for correction. It never saves or plays anything on its own.
@MainActor
@Observable
final class ScanSheetMusicModel {
    private(set) var stage = ScanStage.idle
    private(set) var score: MusicScore?
    private(set) var issues: [ScoreRecognitionIssue] = []
    private(set) var sourceImage: URL?
    /// The components whose license the person still has to accept before the download.
    private(set) var pendingLicense: [MusicReaderComponent] = []
    private(set) var savedURL: URL?
    var instrument = InstrumentProfile.piano

    private let installState: MusicReaderInstallState
    private let installer: MusicReaderInstaller
    private let resolver: MusicReaderReleaseResolver
    private let acceptance: MusicReaderLicenseAcceptanceStore
    private let engine: any ScoreRecognitionEngine
    private let store: WrittenScoreStore
    private let workFolder: URL
    private var pendingInput: URL?

    init(
        installState: MusicReaderInstallState = MusicReaderInstallState(),
        installer: MusicReaderInstaller = MusicReaderInstaller(),
        resolver: MusicReaderReleaseResolver = MusicReaderReleaseResolver(),
        acceptance: MusicReaderLicenseAcceptanceStore = MusicReaderLicenseAcceptanceStore(),
        engine: any ScoreRecognitionEngine = AudiverisBridge(),
        store: WrittenScoreStore = WrittenScoreStore(),
        workFolder: URL = FileManager.default.temporaryDirectory.appendingPathComponent("SakuraAgentScan-\(UUID().uuidString)", isDirectory: true)
    ) {
        self.installState = installState
        self.installer = installer
        self.resolver = resolver
        self.acceptance = acceptance
        self.engine = engine
        self.store = store
        self.workFolder = workFolder
    }

    var isReaderInstalled: Bool { installState.isInstalled }

    /// Measures to look at, in order ("3 measures need a look").
    var measuresNeedingALook: [Int] { ScoreRecognitionValidator.measuresNeedingALook(issues) }

    /// Starts scanning a picture or PDF. Without the reader it waits for the person to agree to the download first.
    func scan(_ input: URL) async {
        pendingInput = input
        sourceImage = input
        savedURL = nil
        guard installState.isInstalled else {
            stage = .readerNeeded
            await prepareLicense()
            return
        }
        await recognize(input)
    }

    /// Looks up the release to show its size and license in the warning.
    private func prepareLicense() async {
        guard let release = try? await resolver.latestRelease() else {
            stage = .failed(appString("Couldn't reach the download page for the music reader. Check the connection and try again."))
            return
        }
        pendingLicense = acceptance.componentsNeedingAcceptance([MusicReaderReleaseResolver.component(for: release)])
    }

    /// The person agreed: record it, download and install the reader, then carry on with the scan.
    func acceptLicenseAndInstall() async {
        guard stage == .readerNeeded else { return }
        acceptance.recordAcceptance(of: pendingLicense)
        stage = .installing(progress: 0)
        do {
            let release = try await resolver.latestRelease()
            acceptance.recordAcceptance(of: [MusicReaderReleaseResolver.component(for: release)])
            try await installer.install(release) { [weak self] fraction in
                Task { @MainActor in
                    if case .installing = self?.stage { self?.stage = .installing(progress: fraction) }
                }
            }
        } catch {
            stage = .failed(appString("The music reader could not be installed. Nothing was changed."))
            return
        }
        pendingLicense = []
        if let input = pendingInput { await recognize(input) } else { stage = .idle }
    }

    /// The person declined the download; nothing was fetched.
    func declineInstall() {
        pendingLicense = []
        stage = .idle
    }

    private func recognize(_ input: URL) async {
        stage = .recognizing
        do {
            let prepared = try ScanInputPreparer.prepare(input, workFolder: workFolder)
            let result = try await engine.recognize(input: prepared, workFolder: workFolder)
            score = result
            issues = ScoreRecognitionValidator.issues(in: result, instrument: instrument)
            stage = .review
        } catch ScoreRecognitionError.timedOut {
            stage = .failed(appString("Reading the page took too long and was stopped. Try a smaller or clearer picture."))
        } catch ScoreRecognitionError.noScoreProduced {
            stage = .failed(appString("No music could be read from this picture. Try a straighter, brighter photo or a PDF."))
        } catch {
            stage = .failed(appString("This picture could not be read."))
        }
    }

    /// Keeps the checked score (after her corrections) as a normal piece, next to a copy of the picture it came from.
    @discardableResult
    func save(_ corrected: MusicScore, named name: String) -> URL? {
        guard let url = try? store.save(corrected, named: name) else { return nil }
        if let image = sourceImage, FileManager.default.fileExists(atPath: image.path) {
            let copy = url.deletingPathExtension().appendingPathExtension(image.pathExtension)
            try? FileManager.default.copyItem(at: image, to: copy)
        }
        savedURL = url
        return url
    }

    func reset() {
        stage = .idle
        score = nil
        issues = []
        pendingInput = nil
        pendingLicense = []
    }
}
