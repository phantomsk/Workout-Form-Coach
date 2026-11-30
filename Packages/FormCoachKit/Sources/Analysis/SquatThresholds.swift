import Foundation

/// Every tunable number for squat analysis, in one place.
///
/// Codable so a threshold set can be saved next to each evaluation result.
/// The rep-segmentation values are *ratios of standing hip height*: 1.0 is the
/// lifter's standing hip height, 0.9 is 10% lower. Hip height is already in
/// shin lengths (see `SquatFeatures.hipHeight`), and the ratio additionally
/// removes the lifter's body proportions, so the values hold for any lifter,
/// distance, and camera view.
/// Fault thresholds will be added here as the fault checks are built.
///
/// The defaults are starting values chosen on synthetic data; tune them on real
/// recordings.
public struct SquatThresholds: Sendable, Codable, Equatable {
    /// At or above this ratio the lifter counts as standing.
    /// 0.97 is roughly a 155 degree knee.
    public var standingRatio: Double
    /// Below this ratio a descent has started. The gap to `standingRatio` is the
    /// hysteresis band that stops jitter at the top from starting reps.
    public var descentStartRatio: Double
    /// A rep counts only if the hip dropped to this ratio or lower. 0.90 is
    /// roughly a 125 degree knee (about 45 degrees of bend); shallower bobs are
    /// ignored. Shallow reps that pass this still count, so the depth check can
    /// flag them.
    public var countedDepthRatio: Double
    /// How far the ratio must rise above the lowest point to confirm the
    /// bottom of the rep and switch to ascending.
    public var bottomReversalRatio: Double
    /// Reps faster than this (seconds, standing to standing) are rejected as noise.
    public var minimumRepDuration: Double
    /// A rep still in progress after this many seconds is abandoned (for
    /// example the lifter sat down or walked off).
    public var maximumRepDuration: Double
    /// If the hip height cannot be measured for longer than this (seconds), the
    /// rep in progress is abandoned and segmentation waits for standing again.
    public var maximumTrackingGap: Double
    /// Time constant (seconds) for raising the standing-height reference when
    /// the hip is measured higher than it. Short, so the reference finds the
    /// real standing height quickly, but not instant, so a single noisy frame
    /// cannot inflate it.
    public var referenceRiseTimeConstant: Double
    /// Time constant (seconds) for lowering the reference while the lifter is
    /// standing (or before tracking starts), so it settles on their natural
    /// standing posture. Never lowered during a rep.
    public var referenceFallTimeConstant: Double

    public static let `default` = SquatThresholds(
        standingRatio: 0.97,
        descentStartRatio: 0.95,
        countedDepthRatio: 0.90,
        bottomReversalRatio: 0.03,
        minimumRepDuration: 0.6,
        maximumRepDuration: 10,
        maximumTrackingGap: 0.5,
        referenceRiseTimeConstant: 0.2,
        referenceFallTimeConstant: 1.0
    )

    public init(
        standingRatio: Double,
        descentStartRatio: Double,
        countedDepthRatio: Double,
        bottomReversalRatio: Double,
        minimumRepDuration: Double,
        maximumRepDuration: Double,
        maximumTrackingGap: Double,
        referenceRiseTimeConstant: Double,
        referenceFallTimeConstant: Double
    ) {
        self.standingRatio = standingRatio
        self.descentStartRatio = descentStartRatio
        self.countedDepthRatio = countedDepthRatio
        self.bottomReversalRatio = bottomReversalRatio
        self.minimumRepDuration = minimumRepDuration
        self.maximumRepDuration = maximumRepDuration
        self.maximumTrackingGap = maximumTrackingGap
        self.referenceRiseTimeConstant = referenceRiseTimeConstant
        self.referenceFallTimeConstant = referenceFallTimeConstant
    }
}
