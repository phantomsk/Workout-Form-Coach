import Foundation

/// A point in view space: origin top-left, y down, units of points.
public struct ViewPoint: Sendable, Equatable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// Maps Vision's normalized joint coordinates onto a view that shows the image.
///
/// Handles the three differences between Vision space and view space:
/// - Vision's origin is bottom-left with y up; views are top-left with y down.
/// - The view scales the image with aspect fill (cropping the overflow, like
///   `AVCaptureVideoPreviewLayer` with `.resizeAspectFill`) or aspect fit.
/// - A mirrored display (front camera preview) flips x.
///
/// The image size must be the orientation-corrected size that Vision analyzed,
/// which is also what the preview shows once its connection is rotated to match.
public struct ViewportMapping: Sendable, Equatable {
    public enum ContentMode: Sendable, Equatable {
        case aspectFill
        case aspectFit
    }

    public let scale: Double
    public let offsetX: Double
    public let offsetY: Double
    public let viewWidth: Double
    public let imageWidth: Double
    public let imageHeight: Double
    public let isMirrored: Bool

    public init(
        imageWidth: Double,
        imageHeight: Double,
        viewWidth: Double,
        viewHeight: Double,
        contentMode: ContentMode,
        isMirrored: Bool
    ) {
        let safeImageWidth = max(imageWidth, 1)
        let safeImageHeight = max(imageHeight, 1)
        let scaleX = viewWidth / safeImageWidth
        let scaleY = viewHeight / safeImageHeight
        let scale = switch contentMode {
        case .aspectFill: max(scaleX, scaleY)
        case .aspectFit: min(scaleX, scaleY)
        }
        self.scale = scale
        self.offsetX = (viewWidth - safeImageWidth * scale) / 2
        self.offsetY = (viewHeight - safeImageHeight * scale) / 2
        self.viewWidth = viewWidth
        self.imageWidth = safeImageWidth
        self.imageHeight = safeImageHeight
        self.isMirrored = isMirrored
    }

    /// Converts a normalized Vision coordinate (origin bottom-left) to a view point.
    /// Points in the cropped region of an aspect-fill view fall outside the bounds.
    public func viewPoint(normalizedX: Double, normalizedY: Double) -> ViewPoint {
        let x = normalizedX * imageWidth * scale + offsetX
        let y = (1 - normalizedY) * imageHeight * scale + offsetY
        return ViewPoint(x: isMirrored ? viewWidth - x : x, y: y)
    }

    public func viewPoint(for joint: Joint) -> ViewPoint {
        viewPoint(normalizedX: joint.x, normalizedY: joint.y)
    }
}
