#if os(iOS)
import AVFoundation
import UIKit

/// A view backed by `AVCaptureVideoPreviewLayer`, set to aspect fill.
///
/// When attached to a `LivePoseSource`, it keeps the preview connection's
/// rotation level with the horizon (via `AVCaptureDevice.RotationCoordinator`)
/// and passes the same angle to the source, so Vision analyzes the image in the
/// orientation the user sees. The preview layer mirrors the front camera
/// automatically; overlay code mirrors x when `PoseFrame.isMirrored` is true.
public final class CameraPreviewView: UIView {
    public override class var layerClass: AnyClass {
        AVCaptureVideoPreviewLayer.self
    }

    public var previewLayer: AVCaptureVideoPreviewLayer {
        // Guaranteed by `layerClass`.
        layer as! AVCaptureVideoPreviewLayer
    }

    private var source: LivePoseSource?
    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var rotationObservation: NSKeyValueObservation?
    private var stateTask: Task<Void, Never>?

    public override init(frame: CGRect) {
        super.init(frame: frame)
        previewLayer.videoGravity = .resizeAspectFill
        isAccessibilityElement = true
        accessibilityLabel = String(localized: "Camera preview")
        accessibilityTraits = .image
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    public func attach(to source: LivePoseSource) {
        guard self.source !== source else { return }
        detach()
        self.source = source
        previewLayer.session = source.captureSession

        let coordinator = AVCaptureDevice.RotationCoordinator(device: source.captureDevice, previewLayer: previewLayer)
        rotationCoordinator = coordinator
        rotationObservation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in self?.applyRotation() }
        }

        // The preview connection only exists once the session has its input,
        // so re-apply the rotation whenever the session starts running.
        let states = source.stateUpdates()
        stateTask = Task { [weak self] in
            for await state in states where state == .running {
                self?.applyRotation()
            }
        }
        applyRotation()
    }

    public func detach() {
        rotationObservation?.invalidate()
        rotationObservation = nil
        stateTask?.cancel()
        stateTask = nil
        rotationCoordinator = nil
        previewLayer.session = nil
        source = nil
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        applyRotation()
    }

    private func applyRotation() {
        guard let source, let coordinator = rotationCoordinator else { return }
        let angle = coordinator.videoRotationAngleForHorizonLevelPreview
        if let connection = previewLayer.connection, connection.isVideoRotationAngleSupported(angle) {
            connection.videoRotationAngle = angle
        }
        source.setVideoRotationAngle(Double(angle))
    }
}
#endif
