import Foundation

/// Smooths every joint of a pose stream with a One Euro filter per axis, and
/// bridges short tracking dropouts.
///
/// Filtering happens in *height-normalized* image units: x is scaled by
/// width / height so both axes share one scale (the same scale as pixel space,
/// divided by the image height). That keeps the filter from treating the two
/// axes differently on a non-square image, and makes `beta` (which multiplies
/// speed) independent of the camera resolution.
public struct PoseSmoother: Sendable {
    public struct Configuration: Sendable, Codable, Equatable {
        /// Filter settings, in image heights per second for `beta`.
        public var filter: OneEuroFilter.Parameters
        /// How long a joint that stops being detected keeps its last smoothed
        /// position. Bridges brief misses so features do not flicker. After
        /// this, the joint is dropped and its filter restarts when it returns.
        public var holdDuration: Double

        /// Starting values, to be tuned on real recordings.
        public static let `default` = Configuration(
            filter: OneEuroFilter.Parameters(minCutoff: 1.0, beta: 10.0, derivativeCutoff: 1.0),
            holdDuration: 0.25
        )

        public init(filter: OneEuroFilter.Parameters, holdDuration: Double) {
            self.filter = filter
            self.holdDuration = holdDuration
        }
    }

    private struct Track: Sendable {
        var x: OneEuroFilter
        var y: OneEuroFilter
        /// Last smoothed joint, in normalized Vision coordinates.
        var joint: Joint
        var lastSeen: Double
    }

    public let configuration: Configuration
    private var tracks: [JointName: Track] = [:]
    private var lastTimestamp: Double?
    private var lastImageSize: (width: Int, height: Int)?

    public init(configuration: Configuration = .default) {
        self.configuration = configuration
    }

    /// Returns the smoothed version of `frame`. Joints missing from `frame` but
    /// seen within `holdDuration` are carried over at their last smoothed
    /// position.
    public mutating func smooth(_ frame: PoseFrame) -> PoseFrame {
        // A new image size (rotation) or time going backwards (a new stream)
        // makes the old filter state meaningless.
        let size = (width: frame.imageWidth, height: frame.imageHeight)
        if let last = lastTimestamp, frame.timestamp < last { reset() }
        if let lastSize = lastImageSize, lastSize != size { reset() }
        lastTimestamp = frame.timestamp
        lastImageSize = size

        let aspect = frame.imageHeight > 0 ? Double(frame.imageWidth) / Double(frame.imageHeight) : 1
        let t = frame.timestamp

        for (name, raw) in frame.joints {
            var track = tracks[name].flatMap { t - $0.lastSeen <= configuration.holdDuration ? $0 : nil }
                ?? Track(
                    x: OneEuroFilter(parameters: configuration.filter),
                    y: OneEuroFilter(parameters: configuration.filter),
                    joint: raw,
                    lastSeen: t
                )
            let smoothedX = track.x.filter(raw.x * aspect, at: t) / aspect
            let smoothedY = track.y.filter(raw.y, at: t)
            track.joint = Joint(name: name, x: smoothedX, y: smoothedY, confidence: raw.confidence)
            track.lastSeen = t
            tracks[name] = track
        }

        // Drop joints that have been missing for too long.
        tracks = tracks.filter { t - $0.value.lastSeen <= configuration.holdDuration }

        var smoothed = frame
        smoothed.joints = tracks.mapValues(\.joint)
        return smoothed
    }

    public mutating func reset() {
        tracks.removeAll()
        lastTimestamp = nil
        lastImageSize = nil
    }
}
