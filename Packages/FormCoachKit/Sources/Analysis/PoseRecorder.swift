import Foundation

/// Collects pose frames into a `PoseRecording`.
///
/// Record the *raw* frames from the pose source, not smoothed ones, so the
/// smoothing and thresholds can be re-tuned later against the same data.
/// Recordings contain keypoints only, never video.
public struct PoseRecorder: Sendable {
    /// Ten minutes at 30 fps. Frames past this are ignored, which bounds memory.
    public static let defaultMaximumFrames = 18_000

    public let maximumFrames: Int
    public private(set) var frames: [PoseFrame] = []

    public init(maximumFrames: Int = PoseRecorder.defaultMaximumFrames) {
        self.maximumFrames = max(maximumFrames, 1)
    }

    public var isFull: Bool { frames.count >= maximumFrames }

    /// Seconds from the first to the last recorded frame.
    public var duration: Double {
        guard let first = frames.first, let last = frames.last else { return 0 }
        return last.timestamp - first.timestamp
    }

    /// Appends `frame`. Returns false (and drops it) when the recorder is full
    /// or the timestamp goes backwards, which would make the recording invalid.
    @discardableResult
    public mutating func append(_ frame: PoseFrame) -> Bool {
        guard !isFull else { return false }
        if let last = frames.last, frame.timestamp < last.timestamp { return false }
        frames.append(frame)
        return true
    }

    /// The recording so far, with timestamps shifted so the first frame is at 0.
    /// Live camera timestamps are host clock times, which mean nothing in a file.
    public func recording(metadata: PoseRecording.Metadata) -> PoseRecording {
        let start = frames.first?.timestamp ?? 0
        let rebased = frames.map { frame in
            var frame = frame
            frame.timestamp -= start
            return frame
        }
        return PoseRecording(metadata: metadata, frames: rebased)
    }

    public mutating func reset() {
        frames.removeAll()
    }
}

extension PoseRecording {
    /// A file name like `squat_side_P001_20261130-154500.json`: sortable by
    /// time, safe on any file system, and free of personal information as long
    /// as the participant code is anonymous.
    public var suggestedFileName: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let code = metadata.participantCode.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        let parts = [
            metadata.exercise.rawValue,
            metadata.cameraView.rawValue,
            code.isEmpty ? "anon" : code,
            formatter.string(from: metadata.createdAt),
        ]
        return parts.joined(separator: "_") + ".json"
    }
}
