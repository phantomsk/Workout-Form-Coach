import Foundation

/// One detected joint.
///
/// `x` and `y` use Vision's convention: normalized to 0...1 on each axis, with
/// the origin at the bottom-left of the (orientation-corrected, un-mirrored)
/// image. Because both axes are normalized independently, angles must not be
/// computed from these values directly; convert with
/// ``pixelPoint(imageWidth:imageHeight:)`` first.
public struct Joint: Sendable, Codable, Equatable {
    public var name: JointName
    public var x: Double
    public var y: Double
    /// Vision's confidence for this joint, 0...1.
    public var confidence: Double

    public init(name: JointName, x: Double, y: Double, confidence: Double) {
        self.name = name
        self.x = x
        self.y = y
        self.confidence = confidence
    }
}

/// A point in image pixel space: origin bottom-left, y up, units of pixels.
/// Both axes share one scale, so angles and distances computed here are true.
public struct PixelPoint: Sendable, Equatable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

extension Joint {
    /// Converts the normalized Vision coordinate to pixel space using the image size.
    /// The origin stays at the bottom-left (y up).
    public func pixelPoint(imageWidth: Int, imageHeight: Int) -> PixelPoint {
        PixelPoint(x: x * Double(imageWidth), y: y * Double(imageHeight))
    }
}

/// The pose detected in one camera frame, already converted to value types.
public struct PoseFrame: Sendable, Equatable {
    /// Seconds. Monotonic within a stream; for live capture this is the sample
    /// buffer's presentation time. Use timestamps, never frame counts, for any
    /// time-based logic, since frames can be dropped.
    public var timestamp: Double
    /// Joints that passed the confidence threshold. Missing joints were not seen.
    public var joints: [JointName: Joint]
    /// Size in pixels of the orientation-corrected image Vision analyzed.
    public var imageWidth: Int
    public var imageHeight: Int
    /// True when the frame should be *displayed* mirrored (front camera preview).
    /// Joint coordinates are always in the un-mirrored image, so left and right
    /// joints are the lifter's anatomical left and right.
    public var isMirrored: Bool

    public init(
        timestamp: Double,
        joints: [JointName: Joint],
        imageWidth: Int,
        imageHeight: Int,
        isMirrored: Bool
    ) {
        self.timestamp = timestamp
        self.joints = joints
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        self.isMirrored = isMirrored
    }

    /// Convenience initializer from a list of joints (last one wins on duplicates).
    public init(
        timestamp: Double,
        joints: [Joint],
        imageWidth: Int,
        imageHeight: Int,
        isMirrored: Bool
    ) {
        self.init(
            timestamp: timestamp,
            joints: Dictionary(joints.map { ($0.name, $0) }, uniquingKeysWith: { _, last in last }),
            imageWidth: imageWidth,
            imageHeight: imageHeight,
            isMirrored: isMirrored
        )
    }

    public subscript(_ name: JointName) -> Joint? {
        joints[name]
    }

    /// The joint's position in pixel space, or nil if the joint was not detected.
    public func pixelPoint(_ name: JointName) -> PixelPoint? {
        joints[name]?.pixelPoint(imageWidth: imageWidth, imageHeight: imageHeight)
    }
}

// MARK: - Codable

// Joints are encoded as an array in `JointName.allCases` order so the JSON is
// deterministic and each entry is self-describing. Unknown joint names are
// skipped when decoding, so files written by a newer app version that tracks
// more joints still load.
extension PoseFrame: Codable {
    private enum CodingKeys: String, CodingKey {
        case timestamp, joints, imageWidth, imageHeight, isMirrored
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let lossy = try container.decode([LossyJoint].self, forKey: .joints)
        self.init(
            timestamp: try container.decode(Double.self, forKey: .timestamp),
            joints: lossy.compactMap(\.joint),
            imageWidth: try container.decode(Int.self, forKey: .imageWidth),
            imageHeight: try container.decode(Int.self, forKey: .imageHeight),
            isMirrored: try container.decode(Bool.self, forKey: .isMirrored)
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(timestamp, forKey: .timestamp)
        try container.encode(JointName.allCases.compactMap { joints[$0] }, forKey: .joints)
        try container.encode(imageWidth, forKey: .imageWidth)
        try container.encode(imageHeight, forKey: .imageHeight)
        try container.encode(isMirrored, forKey: .isMirrored)
    }
}

/// Decodes a joint, yielding nil instead of failing when the name is unknown.
private struct LossyJoint: Decodable {
    let joint: Joint?

    private enum CodingKeys: String, CodingKey {
        case name, x, y, confidence
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawName = try container.decode(String.self, forKey: .name)
        guard let name = JointName(rawValue: rawName) else {
            joint = nil
            return
        }
        joint = Joint(
            name: name,
            x: try container.decode(Double.self, forKey: .x),
            y: try container.decode(Double.self, forKey: .y),
            confidence: try container.decode(Double.self, forKey: .confidence)
        )
    }
}
