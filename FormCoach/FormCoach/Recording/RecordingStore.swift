import Analysis
import Foundation

#if DEBUG
/// Saves keypoint recordings to `Documents/Recordings`.
///
/// Debug builds expose the Documents folder in the Files app (On My iPhone >
/// FormCoach), so recordings can be copied or AirDropped to a Mac. Files stay
/// on the device unless the user shares them.
enum RecordingStore {
    static var folder: URL {
        URL.documentsDirectory.appending(path: "Recordings", directoryHint: .isDirectory)
    }

    /// Writes `recording` and returns its file URL.
    static func save(_ recording: PoseRecording) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: recording.suggestedFileName)
        try recording.jsonData(prettyPrinted: false).write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }
}
#endif
