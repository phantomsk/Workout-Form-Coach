import Foundation
import Testing
@testable import Analysis

/// Deterministic pseudo-random noise in -1...1, so tests never flake.
private struct Noise {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 11) / Double(1 << 53) * 2 - 1
    }
}

private func standardDeviation(_ values: [Double]) -> Double {
    let mean = values.reduce(0, +) / Double(values.count)
    return sqrt(values.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(values.count))
}

@Suite("OneEuroFilter")
struct OneEuroFilterTests {
    let parameters = OneEuroFilter.Parameters(minCutoff: 1.0, beta: 10.0)

    @Test func firstSamplePassesThrough() {
        var filter = OneEuroFilter(parameters: parameters)
        #expect(filter.value == nil)
        #expect(filter.filter(0.42, at: 3) == 0.42)
        #expect(filter.value == 0.42)
    }

    @Test func constantInputStaysConstant() {
        var filter = OneEuroFilter(parameters: parameters)
        for index in 0..<60 {
            #expect(abs(filter.filter(0.5, at: Double(index) / 30) - 0.5) < 1e-12)
        }
    }

    @Test func reducesJitterOnAStillJoint() {
        var filter = OneEuroFilter(parameters: parameters)
        var noise = Noise(seed: 7)
        var raw: [Double] = [], smoothed: [Double] = []
        for index in 0..<300 {
            let value = 0.5 + 0.005 * noise.next()
            raw.append(value)
            smoothed.append(filter.filter(value, at: Double(index) / 30))
        }
        // Compare after the filter settles.
        let rawSpread = standardDeviation(Array(raw.dropFirst(30)))
        let smoothedSpread = standardDeviation(Array(smoothed.dropFirst(30)))
        #expect(smoothedSpread < rawSpread * 0.5)
    }

    @Test func keepsUpWithFastMovement() {
        // A joint moving at 0.5 image heights per second, a fast squat descent.
        var fast = OneEuroFilter(parameters: parameters)
        var lagging = OneEuroFilter(parameters: .init(minCutoff: 1.0, beta: 0))  // fixed cutoff, like an EMA
        var fastError = 0.0, laggingError = 0.0
        for index in 0..<30 {
            let t = Double(index) / 30
            let truth = 0.5 * t
            fastError = abs(fast.filter(truth, at: t) - truth)
            laggingError = abs(lagging.filter(truth, at: t) - truth)
        }
        #expect(fastError < 0.03)  // under 3% of the image height behind
        #expect(fastError < laggingError / 2)
    }

    @Test func ignoresNonIncreasingTimestamps() {
        var filter = OneEuroFilter(parameters: parameters)
        _ = filter.filter(1.0, at: 1.0)
        let before = filter.filter(2.0, at: 1.1)
        #expect(filter.filter(100.0, at: 1.1) == before)
        #expect(filter.filter(100.0, at: 0.5) == before)
    }

    @Test func handlesIrregularFrameSpacing() {
        var filter = OneEuroFilter(parameters: parameters)
        var t = 0.0
        var output = 0.0
        for gap in [0.033, 0.1, 0.016, 0.25, 0.033, 0.033] {
            t += gap
            output = filter.filter(1.0, at: t)
            #expect(output.isFinite)
        }
        #expect(abs(output - 1.0) < 1e-12)
    }
}

@Suite("PoseSmoother")
struct PoseSmootherTests {
    private func frame(_ t: Double, _ joints: [Joint], width: Int = 720, height: Int = 1280) -> PoseFrame {
        PoseFrame(timestamp: t, joints: joints, imageWidth: width, imageHeight: height, isMirrored: false)
    }

    @Test func stillPoseIsUnchanged() {
        var smoother = PoseSmoother()
        let joints = [
            Joint(name: .leftHip, x: 0.4, y: 0.5, confidence: 0.9),
            Joint(name: .leftKnee, x: 0.45, y: 0.3, confidence: 0.8),
        ]
        var last = frame(0, joints)
        for index in 0..<30 {
            last = smoother.smooth(frame(Double(index) / 30, joints))
        }
        for joint in joints {
            let smoothed = try! #require(last[joint.name])
            #expect(abs(smoothed.x - joint.x) < 1e-12 && abs(smoothed.y - joint.y) < 1e-12)
            #expect(smoothed.confidence == joint.confidence)
        }
    }

    @Test func holdsAJointThroughAShortDropout() {
        var smoother = PoseSmoother()
        let knee = Joint(name: .leftKnee, x: 0.5, y: 0.3, confidence: 0.9)
        _ = smoother.smooth(frame(0.0, [knee]))
        let held = smoother.smooth(frame(0.1, []))
        #expect(held[.leftKnee] != nil)
    }

    @Test func dropsAJointAfterTheHoldDuration() {
        var smoother = PoseSmoother()
        let knee = Joint(name: .leftKnee, x: 0.5, y: 0.3, confidence: 0.9)
        _ = smoother.smooth(frame(0.0, [knee]))
        let gone = smoother.smooth(frame(0.5, []))
        #expect(gone[.leftKnee] == nil)
    }

    @Test func restartsAJointAfterALongGap() {
        var smoother = PoseSmoother()
        _ = smoother.smooth(frame(0.0, [Joint(name: .leftKnee, x: 0.1, y: 0.1, confidence: 0.9)]))
        _ = smoother.smooth(frame(1.0, []))
        // Reappears far away: a fresh filter passes it through instead of easing over.
        let back = smoother.smooth(frame(1.033, [Joint(name: .leftKnee, x: 0.9, y: 0.9, confidence: 0.9)]))
        #expect(abs(back[.leftKnee]!.x - 0.9) < 1e-12)
    }

    @Test func resetsWhenTimeGoesBackwards() {
        var smoother = PoseSmoother()
        _ = smoother.smooth(frame(5.0, [Joint(name: .root, x: 0.1, y: 0.1, confidence: 0.9)]))
        let restarted = smoother.smooth(frame(0.0, [Joint(name: .root, x: 0.9, y: 0.9, confidence: 0.9)]))
        #expect(abs(restarted[.root]!.x - 0.9) < 1e-12)
    }

    @Test func treatsBothAxesAlikeOnANonSquareImage() {
        // The same pixel-space motion along x and y should be smoothed by the
        // same amount, even though the image is twice as tall as it is wide.
        var smoother = PoseSmoother()
        let width = 640, height = 1280
        var lastX = 0.0, lastY = 0.0
        for index in 0..<15 {
            let t = Double(index) / 30
            let pixels = 400.0 * t  // both joints move 400 px/s
            let moving = [
                Joint(name: .leftKnee, x: (100 + pixels) / Double(width), y: 0.5, confidence: 1),
                Joint(name: .rightKnee, x: 0.5, y: (100 + pixels) / Double(height), confidence: 1),
            ]
            let out = smoother.smooth(frame(t, moving, width: width, height: height))
            lastX = out[.leftKnee]!.x * Double(width) - (100 + pixels)
            lastY = out[.rightKnee]!.y * Double(height) - (100 + pixels)
        }
        #expect(abs(lastX - lastY) < 1e-6)
    }
}
