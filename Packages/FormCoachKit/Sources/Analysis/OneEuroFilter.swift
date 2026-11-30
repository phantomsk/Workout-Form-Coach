import Foundation

/// The One Euro filter (Casiez, Roussel, and Vogel, CHI 2012): a low-pass
/// filter whose cutoff rises with the signal's speed.
///
/// When a joint is still, the cutoff stays near `minCutoff` and jitter is
/// smoothed away. When it moves fast, the cutoff rises by `beta` times the
/// speed, so the output keeps up with little lag. A plain exponential moving
/// average has to trade one of those off against the other.
///
/// Driven by timestamps, so dropped frames and frame-rate changes are handled.
public struct OneEuroFilter: Sendable {
    public struct Parameters: Sendable, Codable, Equatable {
        /// Cutoff frequency in Hz when the signal is still. Lower = smoother at rest.
        public var minCutoff: Double
        /// How much the cutoff rises per unit of speed (units per second).
        /// Higher = less lag on fast movement.
        public var beta: Double
        /// Cutoff in Hz for the speed estimate itself.
        public var derivativeCutoff: Double

        public init(minCutoff: Double, beta: Double, derivativeCutoff: Double = 1.0) {
            self.minCutoff = minCutoff
            self.beta = beta
            self.derivativeCutoff = derivativeCutoff
        }
    }

    public var parameters: Parameters

    private var lastTimestamp: Double?
    private var lastValue: Double = 0
    private var lastDerivative: Double = 0

    public init(parameters: Parameters) {
        self.parameters = parameters
    }

    /// The most recent filtered value, or nil before the first sample.
    public var value: Double? {
        lastTimestamp == nil ? nil : lastValue
    }

    /// Filters `value` observed at `timestamp` (seconds) and returns the
    /// smoothed value. The first sample passes through unchanged. A timestamp
    /// that does not move forward returns the previous output unchanged.
    public mutating func filter(_ value: Double, at timestamp: Double) -> Double {
        guard let previousTimestamp = lastTimestamp else {
            lastTimestamp = timestamp
            lastValue = value
            lastDerivative = 0
            return value
        }
        let dt = timestamp - previousTimestamp
        guard dt > 0 else { return lastValue }

        let derivative = (value - lastValue) / dt
        let smoothedDerivative = Self.lowPass(
            derivative,
            previous: lastDerivative,
            alpha: Self.alpha(cutoff: parameters.derivativeCutoff, dt: dt)
        )
        let cutoff = parameters.minCutoff + parameters.beta * abs(smoothedDerivative)
        let smoothed = Self.lowPass(value, previous: lastValue, alpha: Self.alpha(cutoff: cutoff, dt: dt))

        lastTimestamp = timestamp
        lastValue = smoothed
        lastDerivative = smoothedDerivative
        return smoothed
    }

    public mutating func reset() {
        lastTimestamp = nil
        lastValue = 0
        lastDerivative = 0
    }

    /// Smoothing factor for a first-order low-pass filter with the given cutoff.
    static func alpha(cutoff: Double, dt: Double) -> Double {
        let tau = 1 / (2 * .pi * max(cutoff, 1e-6))
        return 1 / (1 + tau / dt)
    }

    private static func lowPass(_ value: Double, previous: Double, alpha: Double) -> Double {
        alpha * value + (1 - alpha) * previous
    }
}
