import Foundation
import Testing
@testable import Analysis

@Suite("PoseRecorder")
struct PoseRecorderTests {
    private func frame(_ t: Double) -> PoseFrame {
        PoseFrame(
            timestamp: t,
            joints: [Joint(name: .root, x: 0.5, y: 0.5, confidence: 0.9)],
            imageWidth: 720,
            imageHeight: 1280,
            isMirrored: true
        )
    }

    private let metadata = PoseRecording.Metadata(
        exercise: .squat,
        cameraView: .side,
        participantCode: "P001",
        createdAt: Date(timeIntervalSince1970: 1_796_053_500),  // 2026-11-30 15:45:00 UTC
        notes: "test",
        expectedRepCount: 5
    )

    @Test func rebasesTimestampsToZero() {
        var recorder = PoseRecorder()
        for t in [5000.0, 5000.033, 5000.066] {
            recorder.append(frame(t))
        }
        let recording = recorder.recording(metadata: metadata)
        #expect(recording.frames.map(\.timestamp).first == 0)
        #expect(abs(recording.duration - 0.066) < 1e-9)
        #expect(recording.frames.allSatisfy { $0.isMirrored })
    }

    @Test func stopsWhenFull() {
        var recorder = PoseRecorder(maximumFrames: 3)
        var accepted: [Bool] = []
        for index in 0..<5 {
            accepted.append(recorder.append(frame(Double(index))))
        }
        #expect(accepted == [true, true, true, false, false])
        #expect(recorder.isFull)
        #expect(recorder.frames.count == 3)
    }

    @Test func rejectsTimestampsGoingBackwards() {
        var recorder = PoseRecorder()
        recorder.append(frame(2))
        let accepted = recorder.append(frame(1))
        #expect(!accepted)
        #expect(recorder.frames.count == 1)
    }

    @Test func roundTripsWithTheHandCount() throws {
        var recorder = PoseRecorder()
        recorder.append(frame(0))
        let recording = recorder.recording(metadata: metadata)
        let decoded = try PoseRecording(jsonData: recording.jsonData())
        #expect(decoded.metadata.expectedRepCount == 5)
        #expect(decoded == recording)
    }

    @Test func oldFilesWithoutAHandCountStillLoad() throws {
        let recording = try Fixtures.squatSide()
        #expect(recording.metadata.expectedRepCount == nil)
    }

    @Test func suggestsASafeFileName() {
        var unsafe = metadata
        unsafe.participantCode = "P 0/0:1"
        #expect(PoseRecording(metadata: metadata, frames: []).suggestedFileName == "squat_side_P001_20261130-154500.json")
        #expect(PoseRecording(metadata: unsafe, frames: []).suggestedFileName == "squat_side_P001_20261130-154500.json")
    }
}
