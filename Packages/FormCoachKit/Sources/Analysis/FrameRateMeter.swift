import Foundation

/// Measures frame rate from frame timestamps over a sliding window.
///
/// Uses frame timestamps rather than wall-clock time, so the reading reflects
/// how many frames the pipeline actually delivered per second of capture time.
public struct FrameRateMeter: Sendable {
    public let window: Double
    private var timestamps: [Double] = []

    public init(window: Double = 1.0) {
        self.window = max(window, 0.01)
    }

    /// Records a frame and returns the current rate in frames per second
    /// (0 until two frames have been seen). A timestamp that goes backwards
    /// resets the window.
    public mutating func record(timestamp: Double) -> Double {
        if let last = timestamps.last, timestamp < last {
            timestamps.removeAll(keepingCapacity: true)
        }
        timestamps.append(timestamp)
        let cutoff = timestamp - window
        if let firstKept = timestamps.firstIndex(where: { $0 >= cutoff }), firstKept > 0 {
            timestamps.removeFirst(firstKept)
        }
        return framesPerSecond
    }

    public var framesPerSecond: Double {
        guard timestamps.count >= 2, let first = timestamps.first, let last = timestamps.last, last > first else {
            return 0
        }
        return Double(timestamps.count - 1) / (last - first)
    }

    public mutating func reset() {
        timestamps.removeAll()
    }
}
