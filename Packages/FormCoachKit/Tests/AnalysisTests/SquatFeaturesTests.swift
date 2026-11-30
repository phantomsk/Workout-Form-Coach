import Foundation
import Testing
@testable import Analysis

@Suite("SquatFeatures")
struct SquatFeaturesTests {
    private let width = 720, height = 1280

    /// Builds a frame from pixel positions (origin bottom-left).
    private func frame(_ joints: [(JointName, Double, Double, Double)], t: Double = 0) -> PoseFrame {
        PoseFrame(
            timestamp: t,
            joints: joints.map { Joint(name: $0.0, x: $0.1 / Double(width), y: $0.2 / Double(height), confidence: $0.3) },
            imageWidth: width,
            imageHeight: height,
            isMirrored: false
        )
    }

    /// A side-view pose with a 90 degree knee and a 45 degree trunk lean.
    private func squatPose(leftConfidence: Double = 0.9, rightConfidence: Double = 0.5) -> PoseFrame {
        let l = leftConfidence, r = rightConfidence
        return frame([
            (.leftAnkle, 300, 200, l), (.leftKnee, 400, 300, l), (.leftHip, 300, 400, l), (.leftShoulder, 400, 500, l),
            (.rightAnkle, 310, 200, r), (.rightKnee, 410, 300, r), (.rightHip, 310, 400, r), (.rightShoulder, 410, 500, r),
            (.neck, 405, 520, 0.9),
        ])
    }

    @Test func measuresKneeHipAndTrunkInPixelSpace() throws {
        var extractor = SquatFeatureExtractor()
        let features = extractor.extract(from: squatPose())
        #expect(features.side == .left)
        #expect(abs(try #require(features.kneeAngle) - 90) < 1e-9)
        #expect(abs(try #require(features.trunkLean) - 45) < 1e-9)
        // Shoulder (400,500), hip (300,400), knee (400,300): 90 degrees at the hip.
        #expect(abs(try #require(features.hipAngle) - 90) < 1e-9)
        // Hip 200 px above the ankle; shin from (300,200) to (400,300) is 141.4 px.
        #expect(abs(try #require(features.hipHeight) - 200 / 100 / 2.0.squareRoot()) < 1e-12)
    }

    @Test func picksTheMoreConfidentLeg() {
        var extractor = SquatFeatureExtractor()
        #expect(extractor.extract(from: squatPose(leftConfidence: 0.4, rightConfidence: 0.9)).side == .right)
    }

    @Test func doesNotFlipLegsOnSmallConfidenceChanges() {
        var extractor = SquatFeatureExtractor(switchMargin: 0.15)
        #expect(extractor.extract(from: squatPose(leftConfidence: 0.8, rightConfidence: 0.7)).side == .left)
        #expect(extractor.extract(from: squatPose(leftConfidence: 0.7, rightConfidence: 0.8)).side == .left)
        #expect(extractor.extract(from: squatPose(leftConfidence: 0.5, rightConfidence: 0.9)).side == .right)
    }

    @Test func switchesLegWhenTheCurrentOneDisappears() {
        var extractor = SquatFeatureExtractor()
        #expect(extractor.extract(from: squatPose()).side == .left)
        var noLeftAnkle = squatPose()
        noLeftAnkle.joints[.leftAnkle] = nil
        #expect(extractor.extract(from: noLeftAnkle).side == .right)
    }

    @Test func fallsBackToNeckWithoutAShoulder() throws {
        var extractor = SquatFeatureExtractor()
        var pose = squatPose()
        pose.joints[.leftShoulder] = nil
        let features = extractor.extract(from: pose)
        #expect(features.trunkLean != nil)
        #expect(features.hipAngle != nil)
    }

    @Test func missingLegGivesEmptyFeatures() {
        var extractor = SquatFeatureExtractor()
        let features = extractor.extract(from: frame([(.neck, 360, 900, 0.9), (.leftHip, 360, 600, 0.9)], t: 2))
        #expect(features == SquatFeatures(timestamp: 2))
    }

    @Test func hipHeightIgnoresDistanceFromTheCamera() throws {
        // The same pose at 60% size (lifter farther away) gives the same hip height.
        let near = squatPose()
        var far = near
        far.joints = near.joints.mapValues { joint in
            var joint = joint
            joint.x = 0.5 + (joint.x - 0.5) * 0.6
            joint.y = 0.5 + (joint.y - 0.5) * 0.6
            return joint
        }
        var a = SquatFeatureExtractor(), b = SquatFeatureExtractor()
        let nearHeight = try #require(a.extract(from: near).hipHeight)
        let farHeight = try #require(b.extract(from: far).hipHeight)
        #expect(abs(nearHeight - farHeight) < 1e-9)
    }

    @Test func fixtureHipHeightFallsDuringReps() throws {
        var extractor = SquatFeatureExtractor()
        let heights = try Fixtures.squatSide().frames.compactMap { extractor.extract(from: $0).hipHeight }
        let standing = try #require(heights.max()), bottom = try #require(heights.min())
        #expect(bottom / standing < 0.75)
    }
}
