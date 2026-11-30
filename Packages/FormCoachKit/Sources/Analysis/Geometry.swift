import Foundation

/// Angle and distance helpers for points in pixel space.
///
/// All inputs are `PixelPoint`s (origin bottom-left, y up, one shared scale on
/// both axes), so the results are true angles and distances in the image.
/// Never pass normalized Vision coordinates here; see ``Joint/pixelPoint(imageWidth:imageHeight:)``.
public enum Geometry {
    /// The interior angle at `vertex` between the rays to `a` and `b`, in
    /// degrees (0...180). Returns nil if either ray has zero length.
    ///
    /// For a knee angle, pass the knee as `vertex` and the hip and ankle as
    /// `a` and `b`: a straight leg is about 180, a deep squat well under 90.
    public static func angle(at vertex: PixelPoint, _ a: PixelPoint, _ b: PixelPoint) -> Double? {
        let v1x = a.x - vertex.x, v1y = a.y - vertex.y
        let v2x = b.x - vertex.x, v2y = b.y - vertex.y
        let lengths = hypot(v1x, v1y) * hypot(v2x, v2y)
        guard lengths > 0, lengths.isFinite else { return nil }
        let cosine = (v1x * v2x + v1y * v2y) / lengths
        return acos(min(max(cosine, -1), 1)) * 180 / .pi
    }

    /// How far the segment from `lower` to `upper` leans away from straight up
    /// in the image, in degrees (0 = vertical, 90 = horizontal, 180 = upside
    /// down). Unsigned, so leaning left and right read the same. Returns nil if
    /// the points coincide.
    ///
    /// Used for trunk lean (hip to shoulder). It assumes the camera is level,
    /// which the setup screen will ask for.
    public static func angleFromVertical(from lower: PixelPoint, to upper: PixelPoint) -> Double? {
        let dx = upper.x - lower.x, dy = upper.y - lower.y
        let length = hypot(dx, dy)
        guard length > 0, length.isFinite else { return nil }
        // Angle between (dx, dy) and the up vector (0, 1).
        return acos(min(max(dy / length, -1), 1)) * 180 / .pi
    }

    public static func distance(_ a: PixelPoint, _ b: PixelPoint) -> Double {
        hypot(b.x - a.x, b.y - a.y)
    }

    public static func midpoint(_ a: PixelPoint, _ b: PixelPoint) -> PixelPoint {
        PixelPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    }
}
