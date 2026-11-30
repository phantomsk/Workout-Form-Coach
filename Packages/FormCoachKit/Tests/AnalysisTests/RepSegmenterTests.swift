import Foundation
import Testing
@testable import Analysis

/// Builds a hip-height signal (as a ratio of standing height) segment by segment.
private struct Signal {
    let fps = 30.0
    let standingHeight: Double
    private(set) var samples: [(t: Double, ratio: Double?)] = []
    private var t = 0.0

    init(standingHeight: Double = 0.36) {
        self.standingHeight = standingHeight
    }

    mutating func hold(_ ratio: Double?, for seconds: Double) {
        for _ in 0..<Int((seconds * fps).rounded()) {
            samples.append((t, ratio))
            t += 1 / fps
        }
    }

    /// A straight line from one ratio to another over `seconds`.
    mutating func ramp(from start: Double, to end: Double, seconds: Double) {
        let count = Int((seconds * fps).rounded())
        for i in 0..<count {
            samples.append((t, start + (end - start) * Double(i) / Double(count)))
            t += 1 / fps
        }
    }

    /// A smooth dip from standing to `depth` and back over `seconds`, holding
    /// at the bottom for `pause` seconds.
    mutating func rep(depth: Double, seconds: Double = 2, pause: Double = 0) {
        let half = seconds / 2
        for i in 0..<Int((half * fps).rounded()) {
            let progress = Double(i) / (half * fps)
            samples.append((t, 1 - (1 - depth) * (1 - cos(progress * .pi)) / 2))
            t += 1 / fps
        }
        hold(depth, for: pause)
        for i in 0..<Int((half * fps).rounded()) {
            let progress = Double(i) / (half * fps)
            samples.append((t, depth + (1 - depth) * (1 - cos(progress * .pi)) / 2))
            t += 1 / fps
        }
    }

    /// Adds deterministic noise of up to `amplitude` (ratio units) to every sample.
    mutating func addNoise(_ amplitude: Double, seed: UInt64 = 1) {
        var state = seed
        samples = samples.map { sample in
            state = state &* 6364136223846793005 &+ 1442695040888963407
            let noise = (Double(state >> 11) / Double(1 << 53) * 2 - 1) * amplitude
            return (sample.t, sample.ratio.map { $0 + noise })
        }
    }

    func features(scale: (Double) -> Double = { _ in 1 }) -> [SquatFeatures] {
        samples.map { sample in
            SquatFeatures(
                timestamp: sample.t,
                hipHeight: sample.ratio.map { $0 * standingHeight * scale(sample.t) }
            )
        }
    }
}

private func run(_ features: [SquatFeatures], thresholds: SquatThresholds = .default) -> (reps: [Rep], segmenter: RepSegmenter) {
    var segmenter = RepSegmenter(thresholds: thresholds)
    let reps = features.compactMap { segmenter.process($0).completedRep }
    return (reps, segmenter)
}

@Suite("RepSegmenter")
struct RepSegmenterTests {
    @Test func countsCleanReps() throws {
        var signal = Signal()
        signal.hold(1, for: 1)
        for _ in 0..<5 {
            signal.rep(depth: 0.65)
            signal.hold(1, for: 0.5)
        }
        let (reps, segmenter) = run(signal.features())
        #expect(reps.map(\.number) == [1, 2, 3, 4, 5])
        #expect(segmenter.repCount == 5)
        #expect(segmenter.phase == .standing)
        for rep in reps {
            #expect(rep.startTime < rep.bottomTime && rep.bottomTime < rep.endTime)
            #expect(abs(rep.lowestHipRatio - 0.65) < 0.01)
            #expect(rep.duration > 1.0 && rep.duration < 2.5)
        }
    }

    @Test func countsNoisyRepsExactly() {
        var signal = Signal()
        signal.hold(1, for: 1)
        for _ in 0..<8 {
            signal.rep(depth: 0.7, seconds: 1.6)
            signal.hold(1, for: 0.4)
        }
        signal.addNoise(0.008)
        #expect(run(signal.features()).reps.count == 8)
    }

    @Test func jitterWhileStandingStartsNothing() {
        var signal = Signal()
        signal.hold(1, for: 5)
        signal.addNoise(0.012)
        let (reps, segmenter) = run(signal.features())
        #expect(reps.isEmpty)
        #expect(segmenter.phase == .standing)
    }

    @Test(arguments: [(0.80, true), (0.89, true), (0.92, false), (0.96, false)])
    func depthDecidesWhetherARepCounts(depth: Double, counts: Bool) {
        var signal = Signal()
        signal.hold(1, for: 1)
        signal.rep(depth: depth)
        signal.hold(1, for: 1)
        #expect(run(signal.features()).reps.count == (counts ? 1 : 0))
    }

    @Test func rejectsBouncesFasterThanTheMinimumDuration() {
        var signal = Signal()
        signal.hold(1, for: 1)
        signal.rep(depth: 0.8, seconds: 0.3)
        signal.hold(1, for: 1)
        #expect(run(signal.features()).reps.isEmpty)
    }

    @Test func pauseAtTheBottomIsOneRep() throws {
        var signal = Signal()
        signal.hold(1, for: 1)
        signal.rep(depth: 0.6, pause: 3)
        signal.hold(1, for: 1)
        let rep = try #require(run(signal.features()).reps.first)
        #expect(rep.duration > 4.5)
    }

    @Test func bounceAtTheBottomIsOneRep() {
        var signal = Signal()
        signal.hold(1, for: 1)
        signal.ramp(from: 1, to: 0.7, seconds: 0.7)
        signal.ramp(from: 0.7, to: 0.8, seconds: 0.3)  // starts rising...
        signal.ramp(from: 0.8, to: 0.65, seconds: 0.4)  // ...then sinks lower
        signal.ramp(from: 0.65, to: 1, seconds: 0.8)
        signal.hold(1, for: 1)
        let reps = run(signal.features()).reps
        #expect(reps.count == 1)
        #expect(abs((reps.first?.lowestHipRatio ?? 0) - 0.65) < 0.01)
    }

    @Test func trackingGapAbandonsTheRepInProgress() {
        var signal = Signal()
        signal.hold(1, for: 1)
        signal.hold(0.8, for: 0.5)  // mid-descent
        signal.hold(nil, for: 1)  // lifter leaves the frame
        signal.hold(1, for: 1)
        let (abandoned, _) = run(signal.features())
        #expect(abandoned.isEmpty)

        signal.rep(depth: 0.7)
        signal.hold(1, for: 0.5)
        #expect(run(signal.features()).reps.count == 1)
    }

    @Test func overlongRepIsAbandoned() {
        var signal = Signal()
        signal.hold(1, for: 1)
        signal.rep(depth: 0.6, pause: 12)  // sat down
        signal.hold(1, for: 1)
        #expect(run(signal.features()).reps.isEmpty)
    }

    @Test func settlesOnTheLiftersStandingPosture() {
        // Tracking starts mid-rep, so the first reference is far too low; then the
        // lifter stands a little less tall than their first upright frame.
        var signal = Signal()
        signal.hold(0.7, for: 0.5)
        signal.ramp(from: 0.7, to: 1.02, seconds: 0.5)
        signal.hold(1.0, for: 3)
        for _ in 0..<3 {
            signal.rep(depth: 0.7)
            signal.hold(1, for: 0.5)
        }
        #expect(run(signal.features()).reps.count == 3)
    }

    @Test func singleNoisyFrameDoesNotInflateStandingHeight() {
        var signal = Signal()
        signal.hold(1, for: 1)
        signal.hold(1.15, for: 1.0 / 30)  // one bad frame
        signal.hold(1, for: 1)
        signal.rep(depth: 0.7)
        signal.hold(1, for: 0.5)
        #expect(run(signal.features()).reps.count == 1)
    }

    @Test func recordsDeepestKneeAngleAndLargestLean() throws {
        var segmenter = RepSegmenter()
        let samples: [(Double, Double, Double)] = [  // (ratio, knee, lean)
            (1, 175, 10), (1, 175, 10), (0.9, 140, 25), (0.7, 85, 40), (0.65, 80, 42),
            (0.75, 95, 35), (0.9, 140, 20), (1, 174, 10),
        ]
        var completed: Rep?
        for (index, sample) in samples.enumerated() {
            let features = SquatFeatures(
                timestamp: Double(index) * 0.2,
                kneeAngle: sample.1,
                trunkLean: sample.2,
                hipHeight: sample.0 * 0.36
            )
            completed = segmenter.process(features).completedRep ?? completed
        }
        let rep = try #require(completed)
        #expect(rep.minimumKneeAngle == 80)
        #expect(rep.maximumTrunkLean == 42)
        #expect(abs(rep.lowestHipRatio - 0.65) < 1e-9)
    }

    @Test func resetClearsCountAndPhase() {
        var signal = Signal()
        signal.hold(1, for: 1)
        signal.rep(depth: 0.7)
        signal.hold(1, for: 1)
        var (_, segmenter) = run(signal.features())
        #expect(segmenter.repCount == 1)
        segmenter.reset()
        #expect(segmenter.repCount == 0)
        #expect(segmenter.phase == .notTracking)
    }
}
