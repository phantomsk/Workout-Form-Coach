import Foundation
import Testing
@testable import Analysis

@Suite("PoseRecording")
struct PoseRecordingTests {
    @Test func decodesFixture() throws {
        let recording = try Fixtures.squatSide()

        #expect(recording.formatVersion == PoseRecording.currentFormatVersion)
        #expect(recording.metadata.exercise == .squat)
        #expect(recording.metadata.cameraView == .side)
        #expect(recording.metadata.participantCode == "SYN000")
        #expect(recording.metadata.createdAt == (try Date("2026-11-30T00:00:00Z", strategy: .iso8601)))
        #expect(recording.frames.count == 60)

        let first = try #require(recording.frames.first)
        #expect(first.imageWidth == 720)
        #expect(first.imageHeight == 1280)
        #expect(first.isMirrored == false)
        #expect(first[.leftKnee] != nil)
        #expect(first[.leftKnee]?.name == .leftKnee)
    }

    @Test func fixtureTimestampsIncreaseAndJointsAreValid() throws {
        let recording = try Fixtures.squatSide()
        let timestamps = recording.frames.map(\.timestamp)
        #expect(zip(timestamps, timestamps.dropFirst()).allSatisfy { $0 < $1 })
        #expect(abs(recording.duration - 59.0 / 15.0) < 0.001)

        for frame in recording.frames {
            for (name, joint) in frame.joints {
                #expect(joint.name == name)
                #expect((0...1).contains(joint.x) && (0...1).contains(joint.y))
                #expect(joint.confidence >= 0.3)
            }
        }
    }

    @Test func roundTripsThroughJSON() throws {
        let original = try Fixtures.squatSide()
        let data = try original.jsonData()
        let decoded = try PoseRecording(jsonData: data)
        #expect(decoded == original)

        // Encoding is deterministic.
        #expect(try decoded.jsonData() == data)
    }

    @Test func encodesJointsAsNamedArrayInCanonicalOrder() throws {
        let frame = PoseFrame(
            timestamp: 1.5,
            joints: [
                Joint(name: .root, x: 0.5, y: 0.5, confidence: 0.9),
                Joint(name: .nose, x: 0.5, y: 0.9, confidence: 0.8),
            ],
            imageWidth: 100,
            imageHeight: 200,
            isMirrored: true
        )
        let json = try #require(String(data: JSONEncoder().encode(frame), encoding: .utf8))
        let nose = try #require(json.range(of: "\"nose\""))
        let root = try #require(json.range(of: "\"root\""))
        #expect(nose.lowerBound < root.lowerBound)
    }

    @Test func rejectsNewerFormatVersion() throws {
        var recording = Fixtures.evenlySpaced(count: 2, interval: 0.1)
        recording.formatVersion = PoseRecording.currentFormatVersion + 1
        let data = try recording.jsonData()

        #expect(throws: PoseRecordingError.unsupportedFormatVersion(found: 2, supported: 1)) {
            try PoseRecording(jsonData: data)
        }
    }

    @Test func ignoresUnknownJointNamesAndKeys() throws {
        let json = """
        {
          "formatVersion": 1,
          "futureField": true,
          "metadata": {
            "exercise": "squat", "cameraView": "front", "participantCode": "P001",
            "createdAt": "2026-11-30T12:00:00Z"
          },
          "frames": [{
            "timestamp": 0.5, "imageWidth": 1280, "imageHeight": 720, "isMirrored": false,
            "joints": [
              {"name": "leftKnee", "x": 0.25, "y": 0.75, "confidence": 0.9},
              {"name": "leftBigToe", "x": 0.2, "y": 0.1, "confidence": 0.9}
            ]
          }]
        }
        """
        let recording = try PoseRecording(jsonData: Data(json.utf8))
        let frame = try #require(recording.frames.first)
        #expect(frame.joints.count == 1)
        #expect(frame[.leftKnee] == Joint(name: .leftKnee, x: 0.25, y: 0.75, confidence: 0.9))
        #expect(recording.metadata.notes == nil)
    }
}
