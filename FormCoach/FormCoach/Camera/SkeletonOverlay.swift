import Analysis
import SwiftUI

/// Draws the skeleton over the camera preview (or a plain background in replay).
///
/// Mapping from Vision coordinates to the view is `ViewportMapping`: flip
/// Vision's bottom-left origin, scale with the same content mode as the preview
/// layer (aspect fill for live video, so cropped edges are accounted for), and
/// mirror x for the front camera. This matches what
/// `AVCaptureVideoPreviewLayer.layerPointConverted(fromCaptureDevicePoint:)`
/// would give, provided the preview and Vision use the same rotation (which
/// `CameraPreviewView` ensures).
/// Unverified on device: alignment on a physical iPhone, front and back
/// cameras, portrait and landscape, still needs checking.
struct SkeletonOverlay: View {
    let skeleton: SkeletonDisplay?
    let contentMode: ViewportMapping.ContentMode

    var body: some View {
        Canvas { context, size in
            guard let skeleton, !skeleton.points.isEmpty else { return }
            let mapping = ViewportMapping(
                imageWidth: Double(skeleton.imageWidth),
                imageHeight: Double(skeleton.imageHeight),
                viewWidth: size.width,
                viewHeight: size.height,
                contentMode: contentMode,
                isMirrored: skeleton.isMirrored
            )
            func point(_ name: JointName) -> CGPoint? {
                guard let p = skeleton.points[name] else { return nil }
                let mapped = mapping.viewPoint(normalizedX: p.x, normalizedY: p.y)
                return CGPoint(x: mapped.x, y: mapped.y)
            }

            var bones = Path()
            for bone in JointName.skeletonBones {
                guard let from = point(bone.from), let to = point(bone.to) else { continue }
                bones.move(to: from)
                bones.addLine(to: to)
            }
            // A dark outline under a bright stroke stays visible on any background.
            context.stroke(bones, with: .color(.black.opacity(0.6)), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
            context.stroke(bones, with: .color(.mint), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))

            let radius = 5.0
            for name in skeleton.points.keys {
                guard let center = point(name) else { continue }
                let dot = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
                context.fill(dot, with: .color(.white))
                context.stroke(dot, with: .color(.black.opacity(0.6)), lineWidth: 1.5)
            }
        }
        .allowsHitTesting(false)
        // The status text describes tracking for VoiceOver; the drawing itself is decorative.
        .accessibilityHidden(true)
    }
}
