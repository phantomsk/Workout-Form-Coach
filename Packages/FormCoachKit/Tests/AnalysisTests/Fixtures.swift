import Foundation
import Testing
@testable import Analysis

enum Fixtures {
    static func squatSideData() throws -> Data {
        let url = try #require(Bundle.module.url(forResource: "squat_side_fixture", withExtension: "json"))
        return try Data(contentsOf: url)
    }

    static func squatSide() throws -> PoseRecording {
        try PoseRecording(jsonData: squatSideData())
    }

    /// A tiny recording with evenly spaced frames, for timing tests.
    static func evenlySpaced(count: Int, interval: Double, start: Double = 0) -> PoseRecording {
        let frames = (0..<count).map { index in
            PoseFrame(
                timestamp: start + Double(index) * interval,
                joints: [Joint(name: .root, x: 0.5, y: Double(index) / Double(max(count, 1)), confidence: 0.9)],
                imageWidth: 720,
                imageHeight: 1280,
                isMirrored: false
            )
        }
        return PoseRecording(
            metadata: .init(
                exercise: .squat,
                cameraView: .side,
                participantCode: "TEST",
                createdAt: Date(timeIntervalSince1970: 1_800_000_000)
            ),
            frames: frames
        )
    }
}
