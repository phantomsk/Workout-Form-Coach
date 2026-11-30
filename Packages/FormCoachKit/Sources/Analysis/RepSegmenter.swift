import Foundation

/// Where the lifter is in the rep cycle.
public enum RepPhase: String, Sendable, Codable, Equatable {
    /// No usable measurement, or waiting for the lifter to stand up before counting.
    case notTracking
    case standing
    case descending
    /// The bottom has been passed (see `Rep.bottomTime`) and the lifter is rising.
    case ascending
}

/// One completed repetition.
public struct Rep: Sendable, Codable, Equatable {
    /// 1-based position in the set.
    public var number: Int
    /// Last moment the lifter was standing before the descent.
    public var startTime: Double
    /// The lowest point of the rep.
    public var bottomTime: Double
    /// First moment the lifter was standing again.
    public var endTime: Double
    /// Lowest hip height as a ratio of standing hip height (1.0 = standing).
    public var lowestHipRatio: Double
    /// Smallest knee angle during the rep, in degrees, if the knee was measured.
    public var minimumKneeAngle: Double?
    /// Largest trunk lean during the rep, in degrees, if it was measured.
    public var maximumTrunkLean: Double?

    public var duration: Double { endTime - startTime }

    public init(
        number: Int,
        startTime: Double,
        bottomTime: Double,
        endTime: Double,
        lowestHipRatio: Double,
        minimumKneeAngle: Double? = nil,
        maximumTrunkLean: Double? = nil
    ) {
        self.number = number
        self.startTime = startTime
        self.bottomTime = bottomTime
        self.endTime = endTime
        self.lowestHipRatio = lowestHipRatio
        self.minimumKneeAngle = minimumKneeAngle
        self.maximumTrunkLean = maximumTrunkLean
    }
}

/// Splits a stream of squat features into reps with a small state machine:
/// standing → descending → ascending → standing.
///
/// The signal is hip height as a ratio of the lifter's standing hip height.
/// Hysteresis bands (`SquatThresholds`) stop jitter near a threshold from
/// starting or ending reps, and a rep must reach a minimum depth and last a
/// minimum time to count. All timing uses frame timestamps.
public struct RepSegmenter: Sendable {
    public struct Output: Sendable, Equatable {
        public var phase: RepPhase
        /// Current hip height as a ratio of standing height, if measured.
        public var hipRatio: Double?
        /// Set on the frame where a rep is counted.
        public var completedRep: Rep?
    }

    public let thresholds: SquatThresholds
    public private(set) var phase: RepPhase = .notTracking
    public private(set) var repCount = 0

    /// Standing hip height, in shin lengths.
    private var reference: Double?
    private var lastMeasuredTime: Double?
    private var lastStandingTime: Double?
    private var inProgress: InProgress?

    private struct InProgress {
        var startTime: Double
        var lowestRatio: Double
        var lowestTime: Double
        var minimumKneeAngle: Double?
        var maximumTrunkLean: Double?
    }

    public init(thresholds: SquatThresholds = .default) {
        self.thresholds = thresholds
    }

    public mutating func process(_ features: SquatFeatures) -> Output {
        let t = features.timestamp
        guard let hipHeight = features.hipHeight, hipHeight > 0 else {
            if let last = lastMeasuredTime, t - last > thresholds.maximumTrackingGap {
                abandon()
            }
            return Output(phase: phase, hipRatio: nil, completedRep: nil)
        }
        let previousTime = lastMeasuredTime
        lastMeasuredTime = t

        updateReference(with: hipHeight, at: t, previousTime: previousTime)
        guard let reference else { return Output(phase: phase, hipRatio: nil, completedRep: nil) }
        let ratio = hipHeight / reference

        var completed: Rep?
        switch phase {
        case .notTracking:
            if ratio >= thresholds.standingRatio {
                phase = .standing
                lastStandingTime = t
            }

        case .standing:
            if ratio >= thresholds.standingRatio {
                lastStandingTime = t
            } else if ratio < thresholds.descentStartRatio {
                phase = .descending
                inProgress = InProgress(startTime: lastStandingTime ?? t, lowestRatio: ratio, lowestTime: t)
            }

        case .descending:
            track(features, ratio: ratio, at: t)
            if let rep = inProgress, ratio >= rep.lowestRatio + thresholds.bottomReversalRatio {
                phase = .ascending
            }
            if ratio >= thresholds.standingRatio {
                completed = finishRep(at: t)
            }

        case .ascending:
            track(features, ratio: ratio, at: t)
            if ratio >= thresholds.standingRatio {
                completed = finishRep(at: t)
            } else if let rep = inProgress, ratio < rep.lowestRatio {
                // Went lower again (for example a bounce at the bottom).
                phase = .descending
            }
        }

        if let rep = inProgress, phase == .descending || phase == .ascending,
            t - rep.startTime > thresholds.maximumRepDuration
        {
            abandon()
        }

        return Output(phase: phase, hipRatio: ratio, completedRep: completed)
    }

    public mutating func reset() {
        phase = .notTracking
        repCount = 0
        reference = nil
        lastMeasuredTime = nil
        lastStandingTime = nil
        inProgress = nil
    }

    // MARK: Private

    private mutating func updateReference(with hipHeight: Double, at t: Double, previousTime: Double?) {
        guard let current = reference else {
            reference = hipHeight
            return
        }
        guard let previousTime, t > previousTime else { return }
        let dt = t - previousTime
        let timeConstant: Double
        if hipHeight > current {
            // Standing height is the highest the hip goes.
            timeConstant = thresholds.referenceRiseTimeConstant
        } else if phase == .notTracking
            || (phase == .standing && hipHeight / current >= thresholds.standingRatio)
        {
            // Settle on the lifter's natural standing posture. Only while they are
            // actually standing, so the start of a descent cannot drag it down.
            timeConstant = thresholds.referenceFallTimeConstant
        } else {
            return  // frozen during a rep
        }
        let alpha = 1 - exp(-dt / max(timeConstant, 1e-6))
        reference = current + alpha * (hipHeight - current)
    }

    private mutating func track(_ features: SquatFeatures, ratio: Double, at t: Double) {
        guard var rep = inProgress else { return }
        if ratio < rep.lowestRatio {
            rep.lowestRatio = ratio
            rep.lowestTime = t
        }
        if let knee = features.kneeAngle {
            rep.minimumKneeAngle = min(rep.minimumKneeAngle ?? knee, knee)
        }
        if let lean = features.trunkLean {
            rep.maximumTrunkLean = max(rep.maximumTrunkLean ?? lean, lean)
        }
        inProgress = rep
    }

    /// Back at standing height: count the rep if it was deep and long enough.
    private mutating func finishRep(at t: Double) -> Rep? {
        defer {
            inProgress = nil
            phase = .standing
            lastStandingTime = t
        }
        guard let rep = inProgress else { return nil }
        let duration = t - rep.startTime
        guard rep.lowestRatio <= thresholds.countedDepthRatio,
            duration >= thresholds.minimumRepDuration
        else { return nil }
        repCount += 1
        return Rep(
            number: repCount,
            startTime: rep.startTime,
            bottomTime: rep.lowestTime,
            endTime: t,
            lowestHipRatio: rep.lowestRatio,
            minimumKneeAngle: rep.minimumKneeAngle,
            maximumTrunkLean: rep.maximumTrunkLean
        )
    }

    private mutating func abandon() {
        inProgress = nil
        phase = .notTracking
        lastStandingTime = nil
    }
}
