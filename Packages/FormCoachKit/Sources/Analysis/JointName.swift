import Foundation

/// The body joints FormCoach uses from Vision's 2D body pose request.
///
/// Raw values are part of the keypoint JSON format (`PoseRecording`), so never
/// rename an existing case's raw value; add new cases instead.
public enum JointName: String, Codable, CaseIterable, Sendable, CodingKeyRepresentable {
    case nose
    case neck
    case leftShoulder
    case rightShoulder
    case leftElbow
    case rightElbow
    case leftWrist
    case rightWrist
    case leftHip
    case rightHip
    case leftKnee
    case rightKnee
    case leftAnkle
    case rightAnkle
    /// Vision's root joint: the midpoint between the hips.
    case root
}

/// A line segment between two joints, used to draw the skeleton.
public struct Bone: Hashable, Sendable {
    public let from: JointName
    public let to: JointName

    public init(_ from: JointName, _ to: JointName) {
        self.from = from
        self.to = to
    }
}

extension JointName {
    /// The bones drawn for the skeleton overlay.
    public static let skeletonBones: [Bone] = [
        // Head and torso
        Bone(.nose, .neck),
        Bone(.neck, .leftShoulder),
        Bone(.neck, .rightShoulder),
        Bone(.neck, .root),
        Bone(.root, .leftHip),
        Bone(.root, .rightHip),
        // Arms
        Bone(.leftShoulder, .leftElbow),
        Bone(.leftElbow, .leftWrist),
        Bone(.rightShoulder, .rightElbow),
        Bone(.rightElbow, .rightWrist),
        // Legs
        Bone(.leftHip, .leftKnee),
        Bone(.leftKnee, .leftAnkle),
        Bone(.rightHip, .rightKnee),
        Bone(.rightKnee, .rightAnkle),
    ]
}
