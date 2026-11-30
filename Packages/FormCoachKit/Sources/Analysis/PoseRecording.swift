import Foundation

/// A recorded sequence of pose frames plus metadata.
///
/// This is the keypoint JSON format used for test fixtures, simulator replay,
/// and (later) opt-in data collection. It contains keypoints only, never video.
///
/// Stability rules:
/// - `formatVersion` is bumped only for changes old readers cannot handle.
///   Readers reject files with a newer version than they understand.
/// - Adding optional fields or new joint names does not need a version bump:
///   unknown keys and unknown joint names are ignored when decoding.
/// - `createdAt` is stored as ISO 8601 at one-second precision.
public struct PoseRecording: Sendable, Codable, Equatable {
    public static let currentFormatVersion = 1

    public var formatVersion: Int
    public var metadata: Metadata
    public var frames: [PoseFrame]

    public init(
        metadata: Metadata,
        frames: [PoseFrame],
        formatVersion: Int = PoseRecording.currentFormatVersion
    ) {
        self.formatVersion = formatVersion
        self.metadata = metadata
        self.frames = frames
    }

    public struct Metadata: Sendable, Codable, Equatable {
        public var exercise: ExerciseKind
        /// The camera position the recording protocol asked for.
        public var cameraView: CameraView
        /// Anonymous participant code (for example "P007"). Never a name.
        public var participantCode: String
        public var createdAt: Date
        /// Free-form note, such as the scripted fault for this set.
        public var notes: String?
        /// Reps in the set as counted by a person, the ground truth for
        /// rep-count accuracy. Optional, so older files still load.
        public var expectedRepCount: Int?

        public init(
            exercise: ExerciseKind,
            cameraView: CameraView,
            participantCode: String,
            createdAt: Date,
            notes: String? = nil,
            expectedRepCount: Int? = nil
        ) {
            self.exercise = exercise
            self.cameraView = cameraView
            self.participantCode = participantCode
            self.createdAt = createdAt
            self.notes = notes
            self.expectedRepCount = expectedRepCount
        }
    }

    /// Duration from the first to the last frame timestamp, in seconds.
    public var duration: Double {
        guard let first = frames.first, let last = frames.last else { return 0 }
        return last.timestamp - first.timestamp
    }
}

/// Exercise identifier stored in recordings.
public enum ExerciseKind: String, Sendable, Codable, CaseIterable {
    case squat
    case deadlift
    case pushUp
}

/// Where the camera sits relative to the lifter.
public enum CameraView: String, Sendable, Codable, CaseIterable {
    case side
    case front
    case unknown
}

public enum PoseRecordingError: Error, Equatable {
    case unsupportedFormatVersion(found: Int, supported: Int)
}

// MARK: - JSON

extension PoseRecording {
    /// Decodes a recording from keypoint JSON, rejecting newer format versions.
    public init(jsonData: Data) throws {
        let decoded = try Self.makeDecoder().decode(PoseRecording.self, from: jsonData)
        guard decoded.formatVersion <= Self.currentFormatVersion else {
            throw PoseRecordingError.unsupportedFormatVersion(
                found: decoded.formatVersion,
                supported: Self.currentFormatVersion
            )
        }
        self = decoded
    }

    public init(contentsOf url: URL) throws {
        try self.init(jsonData: Data(contentsOf: url))
    }

    /// Encodes to keypoint JSON with sorted keys, so output is deterministic.
    public func jsonData(prettyPrinted: Bool = false) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = prettyPrinted ? [.sortedKeys, .prettyPrinted] : [.sortedKeys]
        return try encoder.encode(self)
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
