import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// The "Scan Homework" window: capture or open a page, read it, correct the
/// equations, and insert them into Homework Helper's chat.
struct HomeworkScanWindowView: View {
    let coordinator: HomeworkScanCoordinator

    @State private var camera = CameraCaptureModel()
    @State private var continuityHandle = ContinuityImportHandle()
    @State private var isShowingCamera = false
    @State private var isShowingFileImporter = false

    var body: some View {
        HSplitView {
            pagePane.frame(minWidth: 320)
            equationsPane.frame(minWidth: 320)
        }
        .frame(minWidth: 760, minHeight: 480)
        .background(ContinuityImportAnchor(handle: continuityHandle) { data in
            isShowingCamera = false
            coordinator.loadPage(imageData: data)
        }.frame(width: 0, height: 0))
        .fileImporter(isPresented: $isShowingFileImporter, allowedContentTypes: [.image]) { result in
            loadPage(from: result)
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            loadPage(from: .success(url))
            return true
        }
        .onChange(of: isShowingCamera) { _, isShowing in
            if isShowing { Task { await camera.start() } } else { camera.stop() }
        }
        .onDisappear { camera.stop() }
    }

    // MARK: - Page (left)

    private var pagePane: some View {
        VStack(spacing: 8) {
            captureButtons
            ZStack {
                if isShowingCamera {
                    cameraView
                } else if let data = coordinator.pageImageData, let image = NSImage(data: data) {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .overlay { highlightOverlay }
                } else {
                    ContentUnavailableView(
                        String(localized: "No page yet"),
                        systemImage: "doc.viewfinder",
                        description: Text(String(localized: "Import from an iPhone, use the camera, or open or drop an image of the page."))
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding()
    }

    private var captureButtons: some View {
        HStack {
            Button { continuityHandle.showImportMenu() } label: {
                Label(String(localized: "Import from iPhone"), systemImage: "iphone")
            }
            .help(String(localized: "Import a photo of the page from your iPhone"))
            Button { isShowingCamera.toggle() } label: {
                Label(isShowingCamera ? String(localized: "Close Camera") : String(localized: "Camera"), systemImage: "camera")
            }
            .help(isShowingCamera ? String(localized: "Turn the camera off") : String(localized: "Use the camera to photograph the page"))
            Button { isShowingFileImporter = true } label: {
                Label(String(localized: "Open Image…"), systemImage: "photo")
            }
            .help(String(localized: "Open an image file of the page"))
            Spacer()
        }
    }

    @ViewBuilder
    private var cameraView: some View {
        switch camera.status {
        case .denied:
            ContentUnavailableView(String(localized: "Camera access is off"), systemImage: "camera.badge.ellipsis",
                                   description: Text(String(localized: "Allow SakuraAgent in System Settings → Privacy & Security → Camera.")))
        case .unavailable:
            ContentUnavailableView(String(localized: "No camera found"), systemImage: "camera")
        case .stopped:
            ProgressView()
        case .running:
            CameraPreviewView(session: camera.session)
                .overlay(alignment: .bottom) {
                    Button {
                        Task {
                            if let data = await camera.capturePhoto() {
                                isShowingCamera = false
                                coordinator.loadPage(imageData: data)
                            }
                        }
                    } label: {
                        Label(String(localized: "Take Photo"), systemImage: "camera.circle.fill").font(.title3)
                    }
                    .help(String(localized: "Capture the page now"))
                    .buttonStyle(.borderedProminent)
                    .padding()
                }
        }
    }

    /// Boxes drawn over the page where each equation was found; flagged
    /// ones are orange.
    private var highlightOverlay: some View {
        GeometryReader { geometry in
            ForEach(coordinator.candidates) { candidate in
                if let rect = candidate.sourceRect {
                    Rectangle()
                        .stroke(candidate.needsReview ? Color.orange : Color.green, lineWidth: 2)
                        .frame(width: rect.width * geometry.size.width, height: rect.height * geometry.size.height)
                        .position(x: rect.midX * geometry.size.width, y: rect.midY * geometry.size.height)
                        .opacity(candidate.isIncluded ? 1 : 0.3)
                }
            }
        }
    }

    // MARK: - Equations (right)

    private var equationsPane: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button {
                    Task { await coordinator.scan() }
                } label: {
                    Label(String(localized: "Read Page"), systemImage: "text.viewfinder")
                }
                .help(String(localized: "Read the text and equations on the page"))
                .disabled(coordinator.pageImageData == nil || coordinator.phase == .reading)
                if coordinator.phase == .reading { ProgressView().controlSize(.small) }
                Spacer()
            }
            if let notice = coordinator.notice {
                Label(notice, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
            }
            switch coordinator.phase {
            case .failed(let message):
                Text(message).foregroundStyle(.secondary)
            default:
                equationList
            }
            Spacer(minLength: 0)
            HStack {
                Text(String(localized: "Check each equation — a misread one would be taught wrong."))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(String(localized: "Insert into Chat")) { coordinator.insertAcceptedEquations() }
                .help(String(localized: "Put the recognized text into the chat message"))
                    .buttonStyle(.borderedProminent)
                    .disabled(!coordinator.candidates.contains { $0.isIncluded })
            }
        }
        .padding()
    }

    private var equationList: some View {
        @Bindable var bindableCoordinator = coordinator
        return List($bindableCoordinator.candidates) { $candidate in
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Toggle("", isOn: $candidate.isIncluded).labelsHidden()
                    if let number = candidate.problemNumber { Text(number).font(.caption.bold()) }
                    TextField(String(localized: "Equation"), text: $candidate.plainText)
                        .textFieldStyle(.roundedBorder)
                    if candidate.needsReview {
                        Image(systemName: "exclamationmark.circle.fill")
                            .foregroundStyle(.orange)
                            .help(String(localized: "The two readers disagreed (or only one was available). Check this one."))
                    }
                }
                if !candidate.latex.isEmpty {
                    MathLabelView(latex: candidate.latex, fontSize: 16).frame(height: 32)
                }
            }
        }
    }

    private func loadPage(from result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        if let data = try? Data(contentsOf: url) {
            isShowingCamera = false
            coordinator.loadPage(imageData: data)
        }
    }
}
