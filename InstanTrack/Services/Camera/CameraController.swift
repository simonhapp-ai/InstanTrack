import AVFoundation
import Observation
import SwiftUI
import UIKit

/// The one camera of the app, for photo and barcode mode. Like Snapchat it stays open: it starts with the app and
/// keeps running while Tagebuch or Freunde is in front, so coming back to Erfassen shows a live picture at once.
/// iOS pauses it by itself in the background.
///
/// Nothing here may block the main thread: starting, stopping and configuring an `AVCaptureSession` takes up to
/// seconds and holds a lock, so all of it lives in `CameraCore` on its own queue. The preview is one view that is
/// attached once and then only moved around – attaching a layer while the session starts waits for that lock.
@MainActor
@Observable
final class CameraController {
    enum Status: Equatable { case idle, notAsked, running, denied, unavailable }

    /// One piece of hardware, one controller (a `@State` default would build a new session on every redraw).
    static let shared = CameraController()

    private(set) var status: Status = CameraController.isAvailable ? .idle : .unavailable
    var flashOn = false { didSet { applyTorch() } }
    /// Barcode scanning only reacts while this is on (barcode mode in front).
    var scansBarcodes = false {
        didSet {
            guard scansBarcodes != oldValue else { return }
            lastBarcode = nil
            applyTorch()
        }
    }
    private(set) var lastBarcode: String?

    @ObservationIgnored private let core = CameraCore()
    @ObservationIgnored private var starting = false
    @ObservationIgnored private(set) lazy var preview: CameraPreview.PreviewView = {
        let view = CameraPreview.PreviewView()
        view.previewLayer.videoGravity = .resizeAspectFill
        view.previewLayer.session = core.session
        return view
    }()

    private static let isAvailable: Bool = {
        #if targetEnvironment(simulator)
        false
        #else
        AVCaptureDevice.default(for: .video) != nil
        #endif
    }()

    private init() {}

    /// Opens the camera if it is not open yet. Cheap to call again (tab in front, app active).
    /// `asking`: only a tap may bring up the iOS question – whoever chose "Später" at the start is not asked right after it.
    func start(asking: Bool = false) async {
        guard Self.isAvailable, !starting else { return }
        starting = true
        defer { starting = false }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: break
        case .notDetermined:
            guard asking else { status = .notAsked; return }
            guard await AVCaptureDevice.requestAccess(for: .video) else { status = .denied; return }
        default: status = .denied; return
        }
        _ = preview // attached before the session starts, never while it does
        let running = await core.start { [weak self] code in
            Task { @MainActor in self?.receive(barcode: code) }
        }
        status = running ? .running : .idle
    }

    func capturePhoto() async -> UIImage? {
        guard status == .running, let data = await core.capturePhoto(flash: flashOn) else { return nil }
        return UIImage(data: data)
    }

    /// The flash button doubles as torch while scanning barcodes (dark shelves).
    private func applyTorch() {
        guard Self.isAvailable else { return }
        core.setTorch(flashOn && scansBarcodes)
    }

    private func receive(barcode: String) {
        guard scansBarcodes, barcode != lastBarcode else { return }
        lastBarcode = barcode
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    func resetBarcode() { lastBarcode = nil }
}

/// Session, inputs and outputs. Every access happens on `queue`; `session` itself is only handed to the preview layer.
nonisolated private final class CameraCore: @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "instantrack.camera", qos: .userInitiated)
    private let photoOutput = AVCapturePhotoOutput()
    private let metadataOutput = AVCaptureMetadataOutput()
    private var configured = false
    private var metadataDelegate: MetadataDelegate?
    private var photoDelegates: [Int64: PhotoDelegate] = [:]
    private var torchOn = false

    /// Returns whether the camera is running afterwards.
    func start(onCode: @escaping @Sendable (String) -> Void) async -> Bool {
        await withCheckedContinuation { continuation in
            queue.async {
                if !self.configured { self.configure(onCode: onCode) }
                if !self.session.isRunning { self.session.startRunning() }
                continuation.resume(returning: self.session.isRunning)
            }
        }
    }

    private func configure(onCode: @escaping @Sendable (String) -> Void) {
        configured = true
        // The microphone belongs to `SpeechTranscriber`.
        session.automaticallyConfiguresApplicationAudioSession = false
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo
        if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
           let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) {
            session.addInput(input)
        }
        if session.canAddOutput(photoOutput) { session.addOutput(photoOutput) }
        if session.canAddOutput(metadataOutput) {
            session.addOutput(metadataOutput)
            let delegate = MetadataDelegate(onCode: onCode)
            metadataDelegate = delegate
            metadataOutput.setMetadataObjectsDelegate(delegate, queue: queue)
            let wanted: [AVMetadataObject.ObjectType] = [.ean13, .ean8, .upce]
            metadataOutput.metadataObjectTypes = wanted.filter { metadataOutput.availableMetadataObjectTypes.contains($0) }
        }
        // iOS restarts its media services now and then; the session has to be started again by hand.
        NotificationCenter.default.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil) { [weak self] _ in
            self?.queue.async { [weak self] in
                guard let self, !self.session.isRunning else { return }
                self.session.startRunning()
            }
        }
    }

    func capturePhoto(flash: Bool) async -> Data? {
        await withCheckedContinuation { continuation in
            queue.async {
                // Without a live connection `capturePhoto` raises an exception and ends the app.
                guard self.session.isRunning, let connection = self.photoOutput.connection(with: .video),
                      connection.isActive, connection.isEnabled else {
                    continuation.resume(returning: nil)
                    return
                }
                let settings = AVCapturePhotoSettings()
                if self.photoOutput.supportedFlashModes.contains(.on) { settings.flashMode = flash ? .on : .off }
                let id = settings.uniqueID
                let delegate = PhotoDelegate { data in
                    continuation.resume(returning: data)
                    self.queue.async { self.photoDelegates[id] = nil }
                }
                self.photoDelegates[id] = delegate
                self.photoOutput.capturePhoto(with: settings, delegate: delegate)
            }
        }
    }

    func setTorch(_ on: Bool) {
        queue.async {
            guard on != self.torchOn, let device = AVCaptureDevice.default(for: .video), device.hasTorch,
                  (try? device.lockForConfiguration()) != nil else { return }
            device.torchMode = on ? .on : .off
            device.unlockForConfiguration()
            self.torchOn = on
        }
    }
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

/// The live camera image: a frame around the controller's one preview view.
struct CameraPreview: UIViewRepresentable {
    let camera: CameraController

    func makeUIView(context: Context) -> UIView { UIView() }

    func updateUIView(_ frame: UIView, context: Context) {
        let preview = camera.preview
        guard preview.superview !== frame else { return }
        preview.frame = frame.bounds
        preview.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        frame.addSubview(preview)
    }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}
