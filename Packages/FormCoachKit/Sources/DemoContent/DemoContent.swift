import Analysis
import Foundation

/// Bundled keypoint recordings, shared by the app's replay mode (the simulator
/// has no camera) and the unit tests, so there is exactly one copy of each.
///
/// Every recording here is synthetic: generated, not a real person.
public enum DemoContent {
    /// Two good side-view squats, 60 frames at 15 fps, 720x1280.
    public static var squatSideURL: URL? {
        Bundle.module.url(forResource: "squat_side_fixture", withExtension: "json")
    }

    public static func squatSide() throws -> PoseRecording {
        guard let url = squatSideURL else { throw CocoaError(.fileNoSuchFile) }
        return try PoseRecording(contentsOf: url)
    }
}
