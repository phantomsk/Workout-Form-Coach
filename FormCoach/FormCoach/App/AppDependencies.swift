import Analysis
import Capture
import Foundation
import os

/// Chooses the pose source once, at launch, and hands it to the views.
///
/// This is the only place that decides between the live camera and a replay:
/// views switch on `camera`, and nothing else checks for the simulator.
struct AppDependencies {
    enum Camera {
        /// A physical camera exists. Needs camera permission.
        case live(LivePoseSource)
        /// No camera (the simulator), or replay forced by launch argument.
        /// Plays the bundled fixture on a loop; no permission needed.
        case replay(ReplayPoseSource)
    }

    /// Launch argument that forces the replay source even on a device with a camera.
    static let forceReplayArgument = "-FCReplay"
    static let replayFixtureName = "squat_side_fixture"

    let camera: Camera

    var poseSource: any PoseSource {
        switch camera {
        case let .live(source): source
        case let .replay(source): source
        }
    }

    static func resolve(
        arguments: [String] = ProcessInfo.processInfo.arguments,
        bundle: Bundle = .main
    ) -> AppDependencies {
        if !arguments.contains(forceReplayArgument), let live = LivePoseSource(position: .front) {
            return AppDependencies(camera: .live(live))
        }
        return AppDependencies(camera: .replay(makeReplaySource(bundle: bundle)))
    }

    private static func makeReplaySource(bundle: Bundle) -> ReplayPoseSource {
        let mode = ReplayPoseSource.Mode.paced(speed: 1, loop: true)
        do {
            guard let url = bundle.url(forResource: replayFixtureName, withExtension: "json") else {
                throw CocoaError(.fileNoSuchFile)
            }
            return try ReplayPoseSource(contentsOf: url, mode: mode)
        } catch {
            Logger(subsystem: "dev.formcoach.FormCoach", category: "replay")
                .error("Could not load replay fixture: \(String(describing: error), privacy: .public)")
            assertionFailure("Bundled replay fixture is missing or invalid: \(error)")
            let empty = PoseRecording(
                metadata: .init(exercise: .squat, cameraView: .unknown, participantCode: "NONE", createdAt: .now),
                frames: []
            )
            return ReplayPoseSource(recording: empty, mode: mode)
        }
    }
}
