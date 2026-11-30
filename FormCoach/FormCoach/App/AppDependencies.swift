import Analysis
import Capture
import DemoContent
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

    let camera: Camera

    var poseSource: any PoseSource {
        switch camera {
        case let .live(source): source
        case let .replay(source): source
        }
    }

    static func resolve(arguments: [String] = ProcessInfo.processInfo.arguments) -> AppDependencies {
        if !arguments.contains(forceReplayArgument), let live = LivePoseSource(position: .front) {
            return AppDependencies(camera: .live(live))
        }
        return AppDependencies(camera: .replay(makeReplaySource()))
    }

    private static func makeReplaySource() -> ReplayPoseSource {
        let mode = ReplayPoseSource.Mode.paced(speed: 1, loop: true)
        do {
            return ReplayPoseSource(recording: try DemoContent.squatSide(), mode: mode)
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
