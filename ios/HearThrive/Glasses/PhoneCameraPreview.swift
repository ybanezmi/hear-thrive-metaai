import AVFoundation
import SwiftUI
import UIKit

/// The iPhone's back camera, live, behind the glasses view when the glasses camera isn't available.
/// Nothing is recorded or stored.
struct PhoneCameraPreview: UIViewRepresentable {
    static var isAvailable: Bool {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.start()
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {}

    static func dismantleUIView(_ view: PreviewView, coordinator: ()) {
        view.stop()
    }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        private let camera = CameraSession()

        func start() {
            if let preview = layer as? AVCaptureVideoPreviewLayer {
                preview.session = camera.session
                preview.videoGravity = .resizeAspectFill
            }
            camera.start()
        }

        func stop() {
            camera.stop()
        }
    }
}

/// Starting and stopping a capture session blocks, so it happens on its own serial queue.
private final class CameraSession: @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "com.ginjikoibito.hearthrive.phone-camera")
    private var isConfigured = false

    func start() {
        AVCaptureDevice.requestAccess(for: .video) { [self] granted in
            guard granted else { return }
            queue.async { [self] in
                if !isConfigured { configure() }
                if isConfigured && !session.isRunning { session.startRunning() }
            }
        }
    }

    func stop() {
        queue.async { [self] in
            if session.isRunning { session.stopRunning() }
        }
    }

    private func configure() {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .medium
        guard
            let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
            let input = try? AVCaptureDeviceInput(device: device),
            session.canAddInput(input)
        else { return }
        session.addInput(input)
        isConfigured = true
    }
}
