import Foundation
import Testing
@testable import Analysis

/// Golden tests on real recorded sets: every recording in `Fixtures/recorded`
/// with a hand count must be counted within one rep. Prints a table with the
/// exact-match rate, the number the plan's evaluation reports.
@Suite("Recorded sets")
struct RecordedSetsTests {
    static func recordingURLs() throws -> [URL] {
        guard let folder = Bundle.module.url(forResource: "recorded", withExtension: nil) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    @Test func repCountsAreWithinOneOfTheHandCount() throws {
        var rows: [(name: String, expected: Int, counted: Int)] = []
        for url in try Self.recordingURLs() {
            let recording = try PoseRecording(contentsOf: url)
            guard let expected = recording.metadata.expectedRepCount else { continue }
            let counted = FramePipeline.reps(in: recording).count
            rows.append((url.lastPathComponent, expected, counted))
            #expect(abs(counted - expected) <= 1, "\(url.lastPathComponent): counted \(counted), hand count \(expected)")
        }

        guard !rows.isEmpty else {
            print("Recorded sets: none yet. See Tests/AnalysisTests/Fixtures/recorded/README.md.")
            return
        }
        let exact = rows.filter { $0.expected == $0.counted }.count
        let withinOne = rows.filter { abs($0.expected - $0.counted) <= 1 }.count
        print("Recorded sets: \(rows.count) | exact \(exact) | within one \(withinOne)")
        for row in rows {
            print("  \(row.name): hand \(row.expected), counted \(row.counted)")
        }
    }
}
