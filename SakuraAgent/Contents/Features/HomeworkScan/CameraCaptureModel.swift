@preconcurrency import AVFoundation
import AppKit
import Observation
import SwiftUI

/// A live camera for photographing a homework page. Uses the system's
/// preferred camera, which includes an iPhone through Continuity Camera
/// (and its Desk View). Permission is requested the first time it starts.
@MainActor
@Observable
final class CameraCaptureModel {
    enum Status: Equatable {
        case stopped
        case running
        case denied
        case unavailable
    }

    private(set) var status: Status = .stopped
    // `AVCaptureSession` isn't `Sendable`; it's only configured on the main
    // actor and started/stopped on `sessionQueue`.
    nonisolated(unsafe) let session = AVCaptureSession()
    private let photoOutput = AVCapturePhotoOutput()
    private let sessionQueue = DispatchQueue(label: "SakuraAgent.CameraCapture")
    private var isConfigured = false
    private var activePhotoDelegate: PhotoCaptureDelegate?

    func start() async {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            break
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .video) else { status = .denied; return }
        default:
            status = .denied
            return
        }
        guard configureSessionIfNeeded() else { status = .unavailable; return }
        let session = session
        sessionQueue.async { session.startRunning() }
        status = .running
    }

    func stop() {
        let session = session
        sessionQueue.async { session.stopRunning() }
        status = .stopped
    }

    /// Takes one still photo and returns its bytes (nil on failure).
    func capturePhoto() async -> Data? {
        guard status == .running else { return nil }
        return await withCheckedContinuation { continuation in
            let delegate = PhotoCaptureDelegate { data in continuation.resume(returning: data) }
            activePhotoDelegate = delegate
            photoOutput.capturePhoto(with: AVCapturePhotoSettings(), delegate: delegate)
        }
    }

    private func configureSessionIfNeeded() -> Bool {
        if isConfigured { return true }
        guard
            let camera = AVCaptureDevice.systemPreferredCamera,
            let input = try? AVCaptureDeviceInput(device: camera)
        else { return false }
        session.beginConfiguration()
        session.sessionPreset = .photo
        guard session.canAddInput(input), session.canAddOutput(photoOutput) else {
            session.commitConfiguration()
            return false
        }
        session.addInput(input)
        session.addOutput(photoOutput)
        session.commitConfiguration()
        isConfigured = true
        return true
    }
}

private final class PhotoCaptureDelegate: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    private let completion: @Sendable (Data?) -> Void

    init(completion: @escaping @Sendable (Data?) -> Void) {
        self.completion = completion
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        completion(error == nil ? photo.fileDataRepresentation() : nil)
    }
}

/// Shows the live camera feed.
struct CameraPreviewView: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        let previewLayer = AVCaptureVideoPreviewLayer(session: session)
        previewLayer.videoGravity = .resizeAspect
        view.layer = previewLayer
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
