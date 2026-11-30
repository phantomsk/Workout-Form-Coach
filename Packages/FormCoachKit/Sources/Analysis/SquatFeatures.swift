import Foundation

public enum BodySide: String, Sendable, Codable, CaseIterable {
    case left
    case right
}

/// Per-frame squat measurements, computed in pixel space.
///
/// Every value is optional because the joints it needs may not be visible.
public struct SquatFeatures: Sendable, Equatable {
    public var timestamp: Double
    /// The leg the measurements come from. In a side view this is the leg
    /// nearer the camera, which Vision detects more confidently.
    public var side: BodySide?
    /// Hip–knee–ankle angle in degrees. About 170–180 standing; under 90 below parallel.
    public var kneeAngle: Double?
    /// Shoulder–hip–knee angle in degrees (neck stands in for a missing shoulder).
    public var hipAngle: Double?
    /// Hip-to-shoulder lean from vertical, in degrees. 0 is upright.
    public var trunkLean: Double?
    /// Height of the hip above the ankle, measured in shin lengths (knee to
    /// ankle). About 2 when standing; it falls as the lifter squats.
    ///
    /// Rep segmentation uses this rather than the knee angle because it reads
    /// the same from the side or the front (a front view hides most of the knee
    /// bend). Dividing by the shin, which keeps its length through a squat,
    /// cancels out the lifter's size and distance from the camera, so stepping
    /// closer or farther does not look like a squat.
    public var hipHeight: Double?

    public init(
        timestamp: Double,
        side: BodySide? = nil,
        kneeAngle: Double? = nil,
        hipAngle: Double? = nil,
        trunkLean: Double? = nil,
        hipHeight: Double? = nil
    ) {
        self.timestamp = timestamp
        self.side = side
        self.kneeAngle = kneeAngle
        self.hipAngle = hipAngle
        self.trunkLean = trunkLean
        self.hipHeight = hipHeight
    }
}

/// Computes `SquatFeatures` from (smoothed) pose frames.
///
/// Stateful only in which leg it measures: it sticks with the current leg
/// unless the other one becomes clearly more confident, so the measurements do
/// not jump between legs from frame to frame.
public struct SquatFeatureExtractor: Sendable {
    /// How much more confident (mean of hip, knee, ankle) the other leg must be
    /// before switching to it.
    public var switchMargin: Double
    private var currentSide: BodySide?

    public init(switchMargin: Double = 0.15) {
        self.switchMargin = switchMargin
    }

    public mutating func extract(from frame: PoseFrame) -> SquatFeatures {
        var features = SquatFeatures(timestamp: frame.timestamp)
        guard let side = chooseSide(frame) else {
            currentSide = nil
            return features
        }
        currentSide = side
        features.side = side

        let names = side.legJoints
        guard
            let hip = frame.pixelPoint(names.hip),
            let knee = frame.pixelPoint(names.knee),
            let ankle = frame.pixelPoint(names.ankle)
        else { return features }

        features.kneeAngle = Geometry.angle(at: knee, hip, ankle)
        let shin = Geometry.distance(knee, ankle)
        if shin > 0 {
            features.hipHeight = (hip.y - ankle.y) / shin
        }
        if let shoulder = frame.pixelPoint(names.shoulder) ?? frame.pixelPoint(.neck) {
            features.hipAngle = Geometry.angle(at: hip, shoulder, knee)
            features.trunkLean = Geometry.angleFromVertical(from: hip, to: shoulder)
        }
        return features
    }

    public mutating func reset() {
        currentSide = nil
    }

    /// The leg to measure: one with hip, knee, and ankle all visible, preferring
    /// the current leg unless the other is clearly more confident.
    private func chooseSide(_ frame: PoseFrame) -> BodySide? {
        func score(_ side: BodySide) -> Double? {
            let names = side.legJoints
            guard let hip = frame[names.hip], let knee = frame[names.knee], let ankle = frame[names.ankle] else {
                return nil
            }
            return (hip.confidence + knee.confidence + ankle.confidence) / 3
        }
        let left = score(.left), right = score(.right)
        switch (left, right) {
        case (nil, nil):
            return nil
        case (.some, nil):
            return .left
        case (nil, .some):
            return .right
        case let (l?, r?):
            switch currentSide {
            case .left?: return r > l + switchMargin ? .right : .left
            case .right?: return l > r + switchMargin ? .left : .right
            case nil: return l >= r ? .left : .right
            }
        }
    }
}

extension BodySide {
    var legJoints: (shoulder: JointName, hip: JointName, knee: JointName, ankle: JointName) {
        switch self {
        case .left: (.leftShoulder, .leftHip, .leftKnee, .leftAnkle)
        case .right: (.rightShoulder, .rightHip, .rightKnee, .rightAnkle)
        }
    }
}
