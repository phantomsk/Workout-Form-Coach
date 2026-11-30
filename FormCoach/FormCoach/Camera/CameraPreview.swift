import Capture
import SwiftUI

/// SwiftUI wrapper for `CameraPreviewView` (an aspect-fill `AVCaptureVideoPreviewLayer`).
struct CameraPreview: UIViewRepresentable {
    let source: LivePoseSource

    func makeUIView(context: Context) -> CameraPreviewView {
        let view = CameraPreviewView(frame: .zero)
        view.attach(to: source)
        return view
    }

    func updateUIView(_ view: CameraPreviewView, context: Context) {
        view.attach(to: source)  // no-op when already attached to this source
    }

    static func dismantleUIView(_ view: CameraPreviewView, coordinator: ()) {
        view.detach()
    }
}
