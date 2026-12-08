import AVFoundation
import Observation
import SwiftUI
import UIKit

/// One camera session for both photo and barcode mode (photo output + metadata output).
/// Session work runs on a private queue; results hop to the main actor as plain values.
@MainActor
@Observable
final class CameraController {
    enum Status: Equatable { case idle, running, denied, unavailable }

    private(set) var status: Status = .idle
    var flashOn = false
    /// Barcode scanning only reacts while this is on (barcode mode).
    var scansBarcodes = false
    private(set) var lastBarcode: String?

    @ObservationIgnored let session = AVCaptureSession()
    @ObservationIgnored private let queue = DispatchQueue(label: "instantrack.camera")
    @ObservationIgnored private let photoOutput = AVCapturePhotoOutput()
    @ObservationIgnored private let metadataOutput = AVCaptureMetadataOutput()
    @ObservationIgnored private var configured = false
    @ObservationIgnored private var photoDelegate: PhotoDelegate?
    @ObservationIgnored private lazy var metadataDelegate = MetadataDelegate { [weak self] code in
        Task { @MainActor in self?.receive(barcode: code) }
    }

    static var isAvailable: Bool {
        #if targetEnvironment(simulator)
        false
        #else
        AVCaptureDevice.default(for: .video) != nil
        #endif
    }

    func start() async {
        guard Self.isAvailable else { status = .unavailable; return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: break
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .video) else { status = .denied; return }
        default: status = .denied; return
        }
        if !configured { configure() }
        let session = session
        queue.async { if !session.isRunning { session.startRunning() } }
        status = .running
    }

    func stop() {
        let session = session
        queue.async { if session.isRunning { session.stopRunning() } }
        if status == .running { status = .idle }
    }

    private func configure() {
        configured = true
        session.beginConfiguration()
        session.sessionPreset = .photo
        if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
           let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) {
            session.addInput(input)
        }
        if session.canAddOutput(photoOutput) { session.addOutput(photoOutput) }
        if session.canAddOutput(metadataOutput) {
            session.addOutput(metadataOutput)
            metadataOutput.setMetadataObjectsDelegate(metadataDelegate, queue: queue)
            let wanted: [AVMetadataObject.ObjectType] = [.ean13, .ean8, .upce]
            metadataOutput.metadataObjectTypes = wanted.filter { metadataOutput.availableMetadataObjectTypes.contains($0) }
        }
        session.commitConfiguration()
    }

    func capturePhoto() async -> UIImage? {
        guard status == .running else { return nil }
        let settings = AVCapturePhotoSettings()
        if photoOutput.supportedFlashModes.contains(.on) { settings.flashMode = flashOn ? .on : .off }
        return await withCheckedContinuation { continuation in
            let delegate = PhotoDelegate { data in
                continuation.resume(returning: data.flatMap(UIImage.init(data:)))
            }
            photoDelegate = delegate
            photoOutput.capturePhoto(with: settings, delegate: delegate)
        }
    }

    /// The flash button doubles as torch while scanning barcodes (dark shelves).
    func applyTorch() {
        guard let device = AVCaptureDevice.default(for: .video), device.hasTorch else { return }
        let on = flashOn && scansBarcodes
        queue.async {
            try? device.lockForConfiguration()
            device.torchMode = on ? .on : .off
            device.unlockForConfiguration()
        }
    }

    private func receive(barcode: String) {
        guard scansBarcodes, barcode != lastBarcode else { return }
        lastBarcode = barcode
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    func consumeBarcode() -> String? {
        defer { lastBarcode = nil }
        return lastBarcode
    }

    func resetBarcode() { lastBarcode = nil }
}

nonisolated private final class PhotoDelegate: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    let completion: @Sendable (Data?) -> Void
    init(completion: @escaping @Sendable (Data?) -> Void) { self.completion = completion }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        completion(error == nil ? photo.fileDataRepresentation() : nil)
    }
}

nonisolated private final class MetadataDelegate: NSObject, AVCaptureMetadataOutputObjectsDelegate, @unchecked Sendable {
    let onCode: @Sendable (String) -> Void
    init(onCode: @escaping @Sendable (String) -> Void) { self.onCode = onCode }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
        for object in metadataObjects {
            if let code = (object as? AVMetadataMachineReadableCodeObject)?.stringValue {
                onCode(code)
                return
            }
        }
    }
}

/// The live camera image.
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}
